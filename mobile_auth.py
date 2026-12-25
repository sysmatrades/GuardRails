"""Discord OAuth2 (PKCE) login and signed session tokens for the mobile app.

Configuration (environment):
  MOBILE_DISCORD_CLIENT_ID       Discord application client id
  MOBILE_DISCORD_CLIENT_SECRET   Discord application client secret
  MOBILE_DISCORD_REDIRECT_URI    default https://<backend>/api/mobile/auth/discord/callback
  MOBILE_DISCORD_ALLOWED_USERS   comma-separated Discord user ids allowed to sign in
  MOBILE_SESSION_SECRET          HMAC secret for login tickets and session tokens
                                 (falls back to MOBILE_DISCORD_CLIENT_SECRET then
                                 MOBILE_API_TOKEN so existing deployments keep working)

Tokens are stateless and signed with HMAC-SHA256:
  * login tickets (5 min) are exchanged once for a session token (30 days)
  * session tokens are accepted anywhere the legacy MOBILE_API_TOKEN is accepted

The OAuth web flow uses PKCE. The app opens `/api/mobile/auth/discord/start`
(or its `/login` redirect form), Discord redirects back to the backend callback,
which exchanges the code and then redirects to `guardrails://auth?ticket=...`.
The app passes that ticket to `/api/mobile/auth/exchange` to receive its token.
"""
from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import time
import threading
import urllib.error
import urllib.parse
import urllib.request

DISCORD_AUTHORIZE_URL = "https://discord.com/oauth2/authorize"
DISCORD_TOKEN_URL = "https://discord.com/api/oauth2/token"
DISCORD_ME_URL = "https://discord.com/api/users/@me"
# Cloudflare in front of discord.com rejects Python's default
# `Python-urllib/x.y` User-Agent with "Error 1010: Access denied", so the API
# calls must present a browser-like User-Agent.
_DISCORD_USER_AGENT = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)

OAUTH_COOKIE = "gr_oauth"
OAUTH_COOKIE_MAX_AGE = 600
LOGIN_TICKET_TTL = 300
SESSION_TTL = 30 * 24 * 3600
APP_SCHEME = "guardrails"
DEFAULT_SCOPES = "identify"
_SCHEME_RE = re.compile(r"^[a-z][a-z0-9+.-]{0,30}$")
_RESERVED_SCHEMES = {"http", "https", "file", "javascript", "data", "content"}


class DiscordOAuthError(Exception):
    """Raised when Discord rejects the code exchange or the user is not allowed."""

    def __init__(self, message: str, *, status_code: int = 400):
        super().__init__(message)
        self.message = message
        self.status_code = status_code


# ---------------------------------------------------------------------------
# configuration
# ---------------------------------------------------------------------------

def _env(name: str, default: str = "") -> str:
    return os.environ.get(name, default).strip()


def client_id() -> str:
    return _env("MOBILE_DISCORD_CLIENT_ID")


def client_secret() -> str:
    return _env("MOBILE_DISCORD_CLIENT_SECRET")


def redirect_uri() -> str:
    explicit = _env("MOBILE_DISCORD_REDIRECT_URI")
    if explicit:
        return explicit
    public = _env("PUBLIC_BASE_URL", "https://guardrails.example.com").rstrip("/")
    return f"{public}/api/mobile/auth/discord/callback"


def allowed_users() -> set[str]:
    raw = _env("MOBILE_DISCORD_ALLOWED_USERS")
    return {part.strip() for part in raw.split(",") if part.strip()}


def app_scheme() -> str:
    """Configured custom URL scheme, falling back to `guardrails` if the env
    value is malformed or a reserved web scheme."""
    raw = _env("MOBILE_OAUTH_APP_SCHEME", APP_SCHEME).lower()
    if _SCHEME_RE.match(raw) and raw not in _RESERVED_SCHEMES:
        return raw
    return APP_SCHEME


def sanitize_scheme(raw: str | None) -> str:
    """Only the configured deep-link scheme is honoured; anything else falls
    back to it so a crafted link cannot redirect the ticket to another app."""
    configured = app_scheme()
    candidate = (raw or "").strip().lower()
    if candidate and candidate == configured.lower():
        return configured
    return configured


def signing_secret() -> str:
    return (
        _env("MOBILE_SESSION_SECRET")
        or client_secret()
        or _env("MOBILE_API_TOKEN")
    )


def is_configured() -> bool:
    return bool(client_id() and client_secret() and signing_secret() and allowed_users())


# ---------------------------------------------------------------------------
# base64url / signed tokens
# ---------------------------------------------------------------------------

def _b64e(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64d(text: str) -> bytes:
    pad = "=" * (-len(text) % 4)
    return base64.urlsafe_b64decode(text + pad)


def _sign(payload_b64: str) -> str:
    secret = signing_secret()
    if not secret:
        raise ValueError("mobile auth signing secret is not configured")
    sig = hmac.new(secret.encode("utf-8"), payload_b64.encode("ascii"), hashlib.sha256).digest()
    return _b64e(sig)


def encode_token(payload: dict) -> str:
    body = _b64e(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    return f"{body}.{_sign(body)}"


def decode_token(token: str, *, expected_kind: str | None = None, now: float | None = None) -> dict | None:
    """Return the payload if the token is authentic, unexpired and of the right kind."""
    if not token or token.count(".") != 1:
        return None
    body, sig = token.split(".", 1)
    try:
        expected = _sign(body)
    except ValueError:
        return None
    if not hmac.compare_digest(sig, expected):
        return None
    try:
        payload = json.loads(_b64d(body).decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return None
    if not isinstance(payload, dict):
        return None
    if expected_kind is not None and payload.get("kind") != expected_kind:
        return None
    exp = payload.get("exp")
    if not isinstance(exp, (int, float)):
        return None
    if (now if now is not None else time.time()) >= exp:
        return None
    return payload


def create_login_ticket(discord_user: dict, *, now: float | None = None) -> str:
    ts = now if now is not None else time.time()
    return encode_token({
        "kind": "login",
        "sub": str(discord_user.get("id", "")),
        "username": str(discord_user.get("username", "")),
        "global_name": str(discord_user.get("global_name") or ""),
        "avatar": str(discord_user.get("avatar") or ""),
        "iat": int(ts),
        "exp": int(ts + LOGIN_TICKET_TTL),
        "jti": secrets.token_hex(12),
    })


def verify_login_ticket(ticket: str, *, now: float | None = None) -> dict | None:
    return decode_token(ticket, expected_kind="login", now=now)


_USED_TICKETS: dict[str, float] = {}
_USED_TICKETS_LOCK = threading.Lock()


def consume_login_ticket(ticket: str, *, now: float | None = None) -> dict | None:
    """Verify a login ticket and burn it so it cannot be replayed."""
    payload = verify_login_ticket(ticket, now=now)
    if not payload:
        return None
    jti = str(payload.get("jti", ""))
    if not jti:
        return None
    ts = now if now is not None else time.time()
    with _USED_TICKETS_LOCK:
        # prune expired entries so the map cannot grow without bound
        for key in [k for k, exp in _USED_TICKETS.items() if exp <= ts]:
            _USED_TICKETS.pop(key, None)
        if jti in _USED_TICKETS:
            return None
        _USED_TICKETS[jti] = float(payload.get("exp", ts + LOGIN_TICKET_TTL))
    return payload


def create_session(discord_user: dict, *, now: float | None = None) -> tuple[str, int]:
    ts = now if now is not None else time.time()
    exp = int(ts + SESSION_TTL)
    token = encode_token({
        "kind": "session",
        "sub": str(discord_user.get("id", "")),
        "username": str(discord_user.get("username", "")),
        "global_name": str(discord_user.get("global_name") or ""),
        "avatar": str(discord_user.get("avatar") or ""),
        "iat": int(ts),
        "exp": exp,
        "jti": secrets.token_hex(8),
    })
    return token, exp


def verify_session(token: str, *, now: float | None = None) -> dict | None:
    return decode_token(token, expected_kind="session", now=now)


# ---------------------------------------------------------------------------
# PKCE + state cookie
# ---------------------------------------------------------------------------

def pkce_challenge(verifier: str) -> str:
    return _b64e(hashlib.sha256(verifier.encode("ascii")).digest())


def make_pkce() -> tuple[str, str]:
    verifier = secrets.token_urlsafe(64)
    return verifier, pkce_challenge(verifier)


def new_oauth_cookie(
    next_path: str = "/",
    *,
    now: float | None = None,
    scheme: str | None = None,
) -> tuple[str, str]:
    """Return (cookie_value, state)."""
    ts = now if now is not None else time.time()
    state = secrets.token_urlsafe(24)
    verifier, _challenge = make_pkce()
    payload = {
        "state": state,
        "verifier": verifier,
        "next": next_path or "/",
        "scheme": sanitize_scheme(scheme),
        "exp": int(ts + OAUTH_COOKIE_MAX_AGE),
    }
    body = _b64e(json.dumps(payload, separators=(",", ":"), sort_keys=True).encode("utf-8"))
    cookie = f"{body}.{_sign(body)}"
    return cookie, state


def read_oauth_cookie(cookie_value: str, *, now: float | None = None) -> dict | None:
    if not cookie_value or cookie_value.count(".") != 1:
        return None
    body, sig = cookie_value.split(".", 1)
    try:
        expected = _sign(body)
    except ValueError:
        return None
    if not hmac.compare_digest(sig, expected):
        return None
    try:
        payload = json.loads(_b64d(body).decode("utf-8"))
    except (ValueError, UnicodeDecodeError):
        return None
    if not isinstance(payload, dict):
        return None
    exp = payload.get("exp")
    if not isinstance(exp, (int, float)):
        return None
    if (now if now is not None else time.time()) >= exp:
        return None
    if not payload.get("state") or not payload.get("verifier"):
        return None
    return payload


def safe_next(next_path: str) -> str:
    """Only allow local absolute paths as post-login destinations."""
    if not next_path:
        return "/"
    if not next_path.startswith("/") or next_path.startswith("//"):
        return "/"
    if "\\" in next_path or "\r" in next_path or "\n" in next_path:
        return "/"
    return next_path


def authorize_url(state: str, challenge: str) -> str:
    params = {
        "client_id": client_id(),
        "redirect_uri": redirect_uri(),
        "response_type": "code",
        "scope": DEFAULT_SCOPES,
        "state": state,
        "code_challenge": challenge,
        "code_challenge_method": "S256",
    }
    return f"{DISCORD_AUTHORIZE_URL}?{urllib.parse.urlencode(params)}"


def app_deep_link(ticket: str, scheme: str | None = None) -> str:
    safe_scheme = sanitize_scheme(scheme)
    return f"{safe_scheme}://auth?{urllib.parse.urlencode({'ticket': ticket})}"


# ---------------------------------------------------------------------------
# Discord HTTP calls (sync; call via asyncio.to_thread from async endpoints)
# ---------------------------------------------------------------------------

def _http_json(request: urllib.request.Request, timeout: float = 15.0) -> dict:
    try:
        with urllib.request.urlopen(request, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        detail = ""
        try:
            detail = exc.read().decode("utf-8", "replace")[:300]
        except Exception:
            pass
        raise DiscordOAuthError(f"Discord rejected the sign-in ({exc.code}). {detail}".strip(), status_code=400) from exc
    except Exception as exc:  # network errors
        raise DiscordOAuthError(f"Could not reach Discord. {exc}", status_code=502) from exc


def exchange_code(code: str, verifier: str) -> dict:
    """Exchange an authorization code for a Discord profile, enforcing the allowlist."""
    if not code or not verifier:
        raise DiscordOAuthError("Missing authorization code.", status_code=400)
    if not client_id() or not client_secret():
        raise DiscordOAuthError("Discord login is not configured.", status_code=503)
    form = urllib.parse.urlencode({
        "client_id": client_id(),
        "client_secret": client_secret(),
        "grant_type": "authorization_code",
        "code": code,
        "redirect_uri": redirect_uri(),
        "code_verifier": verifier,
    }).encode("utf-8")
    token_req = urllib.request.Request(
        DISCORD_TOKEN_URL,
        data=form,
        headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Accept": "application/json",
            "User-Agent": _DISCORD_USER_AGENT,
        },
        method="POST",
    )
    token_data = _http_json(token_req)
    access_token = token_data.get("access_token")
    if not access_token:
        raise DiscordOAuthError("Discord did not return an access token.", status_code=400)
    me_req = urllib.request.Request(
        DISCORD_ME_URL,
        headers={
            "Authorization": f"Bearer {access_token}",
            "Accept": "application/json",
            "User-Agent": _DISCORD_USER_AGENT,
        },
        method="GET",
    )
    profile = _http_json(me_req)
    uid = str(profile.get("id", ""))
    if not uid:
        raise DiscordOAuthError("Discord profile is missing an id.", status_code=400)
    allow = allowed_users()
    if uid not in allow:
        raise DiscordOAuthError("This Discord account is not allowed to use GuardRails.", status_code=403)
    return {
        "id": uid,
        "username": str(profile.get("username", "")),
        "global_name": str(profile.get("global_name") or ""),
        "avatar": str(profile.get("avatar") or ""),
    }


def public_user(payload: dict) -> dict:
    return {
        "id": str(payload.get("sub", "")),
        "username": str(payload.get("username", "")),
        "global_name": str(payload.get("global_name") or ""),
        "avatar": str(payload.get("avatar") or ""),
    }

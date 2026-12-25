"""Unit tests for the mobile Discord OAuth / signed-session helpers (no network)."""

import json
import os
import time
import unittest
from unittest import mock

import mobile_auth


ENV = {
    "MOBILE_DISCORD_CLIENT_ID": "client-123",
    "MOBILE_DISCORD_CLIENT_SECRET": "secret-456",
    "MOBILE_DISCORD_ALLOWED_USERS": "111, 222",
    "MOBILE_SESSION_SECRET": "test-signing-secret",
    "MOBILE_DISCORD_REDIRECT_URI": "https://example.test/api/mobile/auth/discord/callback",
}


class MobileAuthTokenTests(unittest.TestCase):
    def setUp(self):
        self._patch = mock.patch.dict(os.environ, ENV, clear=False)
        self._patch.start()

    def tearDown(self):
        self._patch.stop()

    def test_config_helpers(self):
        self.assertTrue(mobile_auth.is_configured())
        self.assertEqual(mobile_auth.allowed_users(), {"111", "222"})
        self.assertEqual(mobile_auth.app_scheme(), "guardrails")

    def test_login_ticket_is_single_use(self):
        user = {"id": "111", "username": "trader", "global_name": "Trader", "avatar": "abc"}
        ticket = mobile_auth.create_login_ticket(user)
        payload = mobile_auth.consume_login_ticket(ticket)
        self.assertIsNotNone(payload)
        self.assertEqual(payload["sub"], "111")
        self.assertEqual(payload["kind"], "login")
        # Replay must fail.
        self.assertIsNone(mobile_auth.consume_login_ticket(ticket))

    def test_login_ticket_expires(self):
        now = time.time()
        ticket = mobile_auth.create_login_ticket({"id": "111"}, now=now)
        self.assertIsNone(mobile_auth.consume_login_ticket(ticket, now=now + mobile_auth.LOGIN_TICKET_TTL + 1))

    def test_session_roundtrip_and_tamper(self):
        user = {"id": "222", "username": "u", "global_name": "", "avatar": ""}
        token, exp = mobile_auth.create_session(user)
        payload = mobile_auth.verify_session(token)
        self.assertIsNotNone(payload)
        self.assertEqual(payload["sub"], "222")
        self.assertGreater(exp, time.time())
        body, sig = token.split(".")
        bad = body[:-1] + ("A" if body[-1] != "A" else "B") + "." + sig
        self.assertIsNone(mobile_auth.verify_session(bad))
        self.assertIsNone(mobile_auth.verify_session(token + "x"))

    def test_login_ticket_cannot_be_used_as_session(self):
        ticket = mobile_auth.create_login_ticket({"id": "111"})
        self.assertIsNone(mobile_auth.verify_session(ticket))

    def test_session_cannot_be_used_as_login_ticket(self):
        token, _ = mobile_auth.create_session({"id": "111"})
        self.assertIsNone(mobile_auth.verify_login_ticket(token))

    def test_oauth_cookie_roundtrip_and_expiry(self):
        cookie, state = mobile_auth.new_oauth_cookie("/chart")
        payload = mobile_auth.read_oauth_cookie(cookie)
        self.assertEqual(payload["state"], state)
        self.assertEqual(payload["next"], "/chart")
        self.assertTrue(payload["verifier"])
        expired = time.time() + mobile_auth.OAUTH_COOKIE_MAX_AGE + 1
        self.assertIsNone(mobile_auth.read_oauth_cookie(cookie, now=expired))

    def test_safe_next(self):
        self.assertEqual(mobile_auth.safe_next("/positions"), "/positions")
        self.assertEqual(mobile_auth.safe_next(""), "/")
        self.assertEqual(mobile_auth.safe_next("https://evil.test"), "/")
        self.assertEqual(mobile_auth.safe_next("//evil.test"), "/")
        self.assertEqual(mobile_auth.safe_next("/a\\b"), "/")

    def test_pkce_challenge_is_s256(self):
        verifier, challenge = mobile_auth.make_pkce()
        self.assertEqual(mobile_auth.pkce_challenge(verifier), challenge)
        self.assertNotEqual(verifier, challenge)

    def test_authorize_url_contains_pkce_and_state(self):
        url = mobile_auth.authorize_url("state-1", "challenge-1")
        self.assertIn("client_id=client-123", url)
        self.assertIn("code_challenge=challenge-1", url)
        self.assertIn("code_challenge_method=S256", url)
        self.assertIn("state=state-1", url)
        self.assertIn("redirect_uri=https%3A%2F%2Fexample.test", url)

    def test_app_deep_link(self):
        link = mobile_auth.app_deep_link("abc.def")
        self.assertTrue(link.startswith("guardrails://auth?"))
        self.assertIn("ticket=abc.def", link)

    def test_only_configured_scheme_is_honoured(self):
        self.assertEqual(mobile_auth.sanitize_scheme("guardrails"), "guardrails")
        self.assertEqual(mobile_auth.sanitize_scheme("GR"),
                         mobile_auth.sanitize_scheme(""))
        self.assertEqual(mobile_auth.sanitize_scheme("evil"), "guardrails")
        self.assertTrue(mobile_auth.app_deep_link("t", "evil").startswith("guardrails://auth?"))
        cookie, _ = mobile_auth.new_oauth_cookie("/", scheme="evil")
        payload = mobile_auth.read_oauth_cookie(cookie)
        self.assertEqual(payload["scheme"], "guardrails")
        with mock.patch.dict(os.environ, {"MOBILE_OAUTH_APP_SCHEME": "grx"}, clear=False):
            self.assertEqual(mobile_auth.sanitize_scheme("grx"), "grx")
            self.assertEqual(mobile_auth.sanitize_scheme("guardrails"), "grx")
            cookie, _ = mobile_auth.new_oauth_cookie("/", scheme="grx")
            self.assertEqual(mobile_auth.read_oauth_cookie(cookie)["scheme"], "grx")
            self.assertTrue(mobile_auth.app_deep_link("t", "grx").startswith("grx://auth?"))
        for bad in ("https", "javascript", "bad scheme!", "1abc"):
            with mock.patch.dict(os.environ, {"MOBILE_OAUTH_APP_SCHEME": bad}, clear=False):
                self.assertEqual(mobile_auth.app_scheme(), "guardrails")

    def test_exchange_code_rejects_unlisted_user(self):
        token_resp = {"access_token": "at"}
        me_resp = {"id": "999", "username": "intruder"}
        with mock.patch.object(mobile_auth, "_http_json", side_effect=[token_resp, me_resp]):
            with self.assertRaises(mobile_auth.DiscordOAuthError) as ctx:
                mobile_auth.exchange_code("code", "verifier")
            self.assertEqual(ctx.exception.status_code, 403)

    def test_exchange_code_returns_allowed_profile(self):
        token_resp = {"access_token": "at"}
        me_resp = {"id": "111", "username": "trader", "global_name": "Trader", "avatar": "a"}
        with mock.patch.object(mobile_auth, "_http_json", side_effect=[token_resp, me_resp]):
            profile = mobile_auth.exchange_code("code", "verifier")
        self.assertEqual(profile["id"], "111")
        self.assertEqual(profile["username"], "trader")

    def test_discord_requests_send_browser_user_agent(self):
        # Cloudflare in front of discord.com blocks Python-urllib's default UA
        # with Error 1010, so every Discord API request must override it.
        captured = []

        class FakeResponse:
            def __init__(self, payload):
                self._body = json.dumps(payload).encode("utf-8")

            def read(self):
                return self._body

            def __enter__(self):
                return self

            def __exit__(self, *exc):
                return False

        def fake_urlopen(req, timeout=15.0):
            captured.append(req)
            if "oauth2/token" in req.full_url:
                return FakeResponse({"access_token": "at"})
            return FakeResponse({"id": "222", "username": "trader", "global_name": "Trader"})

        with mock.patch.object(mobile_auth.urllib.request, "urlopen", side_effect=fake_urlopen):
            profile = mobile_auth.exchange_code("code", "verifier")
        self.assertEqual(profile["id"], "222")
        self.assertEqual(len(captured), 2)
        for req in captured:
            ua = req.get_header("User-agent") or ""
            self.assertTrue(ua)
            self.assertNotIn("Python-urllib", ua)

    def test_http_error_is_reported_as_discord_oauth_error(self):
        import io
        import urllib.error

        body = io.BytesIO(b'{"error": "invalid_grant"}')
        err = urllib.error.HTTPError("https://discord.com/api/v10/oauth2/token", 400, "Bad Request", {}, body)
        req = mobile_auth.urllib.request.Request("https://discord.com/api/v10/oauth2/token")
        with mock.patch.object(mobile_auth.urllib.request, "urlopen", side_effect=err):
            with self.assertRaises(mobile_auth.DiscordOAuthError) as ctx:
                mobile_auth._http_json(req)
        self.assertEqual(ctx.exception.status_code, 400)
        self.assertIn("invalid_grant", ctx.exception.message)


if __name__ == "__main__":
    unittest.main()

# Security Policy

## Reporting a vulnerability

Please **do not** open a public issue for security problems, leaked secrets, or
personal data. Report them privately through GitHub Security Advisories on this
repository (**Security → Report a vulnerability**) or contact
[@sysmatrades](https://github.com/sysmatrades).

Include the affected component (backend, MT5 EA/provisioner, cTrader connector,
Flutter app, installer), reproduction steps, and potential impact. Please allow
time for a fix before public disclosure.

## Deployment notes

GuardRails is self-hosted software that can place real trades. Keep these
points in mind when deploying:

- Treat `.env`, `CREDENTIAL_KEY`, Discord/cTrader secrets, broker credentials
  and `bot_data.db` as sensitive. They are git-ignored and must never be
  committed, pasted into issues or shared in logs.
- Only the Discord bot user, the allowlisted `OWNER_DISCORD_ID`, and configured
  `MOBILE_DISCORD_ALLOWED_USERS` / `OWNER_USER_IDS` should reach privileged
  commands. Set the Discord application's **Allowed Mentions** appropriately.
- Put the backend behind HTTPS (reverse proxy or tunnel). Do not expose the
  backend port directly to the public internet; the bridge and connector are
  designed to run on the same host or a private network.
- Rotate `BRIDGE_TOKEN`, `MOBILE_API_TOKEN`, `CTRADER_CONNECTOR_TOKEN` and
  `MOBILE_SESSION_SECRET` if they are ever exposed. A comma-separated
  `BRIDGE_TOKEN` allows overlap-free rotation.
- Test fully on a demo account before enabling live trading. Review the hardcoded
  limits in `main.py` and `EA_Bridge.mq5` before changing anything.

No credential, broker login, account number, personal domain, IP address or
private identity is required for development or testing. Use synthetic values
like `10000001` and `example.com`.

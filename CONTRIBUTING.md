# Contributing to GuardRails

Issues and pull requests are welcome. GuardRails can place real trades, so
changes that touch risk rules, order handling, position sizing or broker
adapters get extra scrutiny.

## Before you start

- Open an issue describing the bug or feature, the component affected
  (FastAPI backend, MT5 EA, MT5 provisioner, cTrader connector, Flutter app,
  PWA or cTrader cBot), and how you tested it.
- Keep pull requests focused and avoid unrelated formatting/refactoring churn.
- Hardcoded risk limits and the daily loss cap are intentionally not user
  settings. Do not add commands or configuration that loosen them mid-session.

## Development checks

Run the Python tests from the repository root:

```bash
python -m unittest discover -v
```

For the Flutter app:

```bash
cd app
flutter pub get
flutter analyze
flutter test
```

For the legacy PWA (`mobile/`):

```bash
cd mobile
npm ci
npm run build
```

Describe which checks you ran and on which platform. Any live-trading behaviour
should also be verified on a demo account. The MT5 EA and cTrader cBot require
MetaEditor / cTrader Automate; compile them before opening the PR.

## House rules

- **Never commit credentials, broker logins, account numbers, server IPs,
  personal domains, private paths, Discord IDs from a live server, or personal
  data.** Use obvious placeholders (`10000001`, `example.com`, `replace-me`).
- Do not commit `.env`, databases, logs, build output (`*.ex5`, `app/build/`,
  `__pycache__/`) or editor files.
- When adding a new environment variable, document it in `.env.example` and the
  relevant README section.
- Update tests with behaviour changes; include the test evidence in the PR.
- By contributing you agree that your contribution is licensed under the MIT
  License in this repository.

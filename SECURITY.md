# Security policy

Claude Island reads local Claude Code credentials (OAuth in the Keychain, `.token` files) and stores Admin API keys in the Keychain. That's why we take vulnerabilities seriously.

## How to report

**Do not open a public issue** for vulnerabilities.

Use GitHub's [Report a vulnerability](https://github.com/Josealbertonp/claude-island/security/advisories/new) feature (private Security Advisories) and include:

- a description of the problem and its impact;
- steps to reproduce;
- the app and macOS versions.

You should receive a response within 7 days.

## Scope

We are especially interested in:

- leaking of tokens or API keys (logs, UI, files, network);
- unintended writes or changes to Claude Code files;
- unintended command execution, for example in the session "Open" and "End" actions or in the generated `.command` scripts;
- sending data to services other than `api.anthropic.com` (usage) and GitHub (update checks);
- tampering with the in-app updater (download, checksum or signature verification, app replacement).

## Design guarantees

- By default no Claude credential is read at all (limits come from Claude Code's status line). In the opt-in login-token mode, the token is read only at query time and is never copied, logged or refreshed.
- "End session" only sends a signal if the PID still belongs to a `claude` process, which protects against PID reuse.
- There is no telemetry. The app only talks to `api.anthropic.com` (usage) and, for updates, `api.github.com` / `github.com` (can be turned off in Settings → Updates).
- Updates are verified before installing: SHA-256 from the release's `SHA256SUMS.txt`, code signature (`codesign --verify`) and bundle identifier.

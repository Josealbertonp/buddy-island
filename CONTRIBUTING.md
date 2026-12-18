# Contributing to Claude Island

Thanks for your interest! This guide explains how to set up your environment and submit changes.

## Environment

```bash
swift build                      # builds
swift test                       # runs the tests (Swift Testing)
Scripts/build_app.sh debug       # produces the .app to test on your Mac
```

The app's own diagnostic tools:

```bash
.build/debug/ClaudeIsland --self-test       # account and session discovery + 1 real query, without printing secrets
.build/debug/ClaudeIsland --snapshot DIR    # renders the island (all modes), Clawd and the dashboard as PNG
.build/debug/ClaudeIsland --demo            # fictional data (for screenshots and presentations)
.build/debug/ClaudeIsland --click-test      # synthetic clicks on the island buttons (log in ~/Library/Logs/ClaudeIsland/)
```

## Keeping macOS permissions across rebuilds

Ad-hoc signatures change on every build, and macOS ties Accessibility/Automation permissions to the signature, so each rebuild silently loses them. Run once:

```bash
Scripts/setup_local_signing.sh   # creates a local "Claude Island Local" signing identity in your login keychain
```

`Scripts/build_app.sh` then signs local builds with it, and permissions you grant once keep working.

## Publishing a release

```bash
git tag v0.2.0 && git push origin v0.2.0
```

The `Release` workflow tests, builds, packages (`.zip` + `SHA256SUMS.txt`) and publishes to GitHub Releases.

## Structure

- `Sources/ClaudeIslandKit/Core`: models, protocols and networking
- `Sources/ClaudeIslandKit/Services`: providers (Claude, discovery, notifications, system)
- `Sources/ClaudeIslandKit/Infrastructure`: Keychain, SQLite and window management
- `Sources/ClaudeIslandKit/Features`: screens (island, dashboard, Clawd, settings…)
- `Tests/ClaudeIslandKitTests`: tests

Architecture details and decisions are in [DEVELOPMENT.md](DEVELOPMENT.md).

## Project rules

1. **Never log secrets.** Tokens, API keys and `Authorization` headers don't go into logs, errors or the UI. Use `Log.redact` when in doubt.
2. **Read-only** access to Claude Code files. No writing to `~/.claude`, and no refreshing or modifying credentials.
3. **No simulated data.** Without data, show "unavailable". Don't make up reset times.
4. **Undocumented endpoints stay isolated** in their own providers, with error handling and documentation.
5. **Subscription ≠ API.** Subscription limits and API consumption don't mix.
6. **Swift 6 with strict concurrency**, no new warnings.
7. **Tests:** every new business rule needs tests (alerts, lines, state machine, parsers…).

## Pull requests

- Open an issue before large changes.
- Keep PRs small, with a clear description of what changed and how to test it.
- Run `swift test` before submitting. CI runs the build and tests on macOS.
- For visual changes, include screenshots (`--snapshot` helps).
- UI text and Clawd's lines are written in English and translated at runtime (see [Localization](#localization)). New languages are welcome.

By contributing, you agree that your contribution will be licensed under the [MIT license](LICENSE).

## Localization

- Source strings are English and double as lookup keys: wrap every user-visible string with `L("…")`; use `%@` placeholders with `String` arguments (`L("Resets in %@", value)`), never interpolate inside the key.
- pt-BR tables live in `Sources/ClaudeIslandKit/Core/Localization/L10n+UI.swift` and `L10n+Core.swift`; Clawd's Portuguese lines are the `…PT` tables in `PhraseBook.swift`.
- `LocalizationTests` fails if a literal `L("…")` has no Portuguese entry or if placeholders don't match.
- Preview a language with `ClaudeIsland --language pt|en` (combine with `--demo --snapshot DIR` for screenshots).

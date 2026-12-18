# Buddy Island — Development Log

_Last updated: 2026-12-18_

## Environment

| Item | Value |
|---|---|
| macOS | 26.5.2 (Apple Silicon, MacBook with notch) |
| Swift | 6.1.2 (Swift 6 language mode, strict concurrency) |
| Xcode | **not installed** — Command Line Tools only (macOS 15.5 SDK) |
| Build | Swift Package Manager + `Scripts/build_app.sh` (assembles and signs the `.app`) |
| Tests | **Swift Testing** (`swift test`). XCTest isn't available without Xcode. |

## How to run

```bash
swift test                          # 49 tests
Scripts/build_app.sh release        # → build/Buddy Island.app (ad-hoc signature)
open "build/Buddy Island.app"
.build/debug/BuddyIsland --self-test      # discovery + 1 real query per account, no secrets
.build/debug/BuddyIsland --snapshot DIR   # renders the island (3 modes) + Bu states + dashboard as PNG
.build/debug/BuddyIsland --click-test     # synthetic clicks on the island buttons → ~/Library/Logs/BuddyIsland/island.log
```

## Status by phase

### Phase 1 — Foundation ✅
- SPM package: `BuddyIslandKit` (library, testable) + `BuddyIsland` (thin executable).
- `IslandPanel` (borderless, non-activating, transparent NSPanel, level `mainMenu+3`, all Spaces).
- `NotchGeometry` uses `safeAreaInsets` + `auxiliaryTopLeft/RightArea` to measure the notch; displays without a notch use the menu bar height.
- Click-through: the panel ignores mouse events outside the island rectangle (global `mouseMoved` monitor, which doesn't require the Accessibility permission).
- 3 presentations: **compact**, **peek** (Bu pops out with a message) and **expanded**, with a spring transition. Collapses when the mouse leaves or on a click outside.
- Multiple displays: repositions on `didChangeScreenParametersNotification`; display preference in Settings.

### Phase 2 — Bu ✅
- `BuStateMachine` (pure, tested): 11 states, mood derived from real usage, rules (sleeping → only leaves via `wakingUp`).
- `BuScene` (SpriteKit): frame animation, walking with turn-around, jump, running panic, laptop while working, rising “z” while sleeping, “!” when panicking.
- Pixel-art sprites in code (`BuSprites`, 24×18, from the Bu design canvas); `MascotSprites` renders them per tool.
- Personality: `PhraseBook` with **139 lines** in 3 styles (cheerful, zen, sarcastic); `SpeechEngine` with cooldown, frequency, priority, anti-repetition and mute.

### Phase 3 — Accounts ✅
- **Read-only** discovery: `~/.claude.json` (+ `~/.claude`), `$CLAUDE_CONFIG_DIR`, `~/.claude-*`, `~/.config/claude`, extra directories from Settings, and `~/.config/claude/*.token` (`claude-<account>` flow with `.token` files).
- Keychain: Claude Code items are listed **by attributes only** (without reading the secret). Service name: `Claude Code-credentials` (default) or `…-<sha256(dir)[0..8]>` for `CLAUDE_CONFIG_DIR`.
- Account CRUD, primary account, enable/disable monitoring, “Open Claude Code in this account”.
- Admin API keys stored in the app's own Keychain (`dev.buddyisland.secrets`).

### Phase 4 — Usage ✅
- Independent providers (see below), polling every 3 min (configurable), 15 s tick for the countdown and reset confirmation.
- History in SQLite (samples, observed resets, events, API usage per day).

### Phase 5 — Experience ✅ (first version)
- Alerts: 80%, 90%, 20% remaining, 30 min / 5 min until reset, low usage + reset coming up, limit reached, reset completed, weekly coming up, disconnected, authentication failure. Deduplicated per cycle (the key includes the reset time), persisted across restarts.
- Alerts show up on the island (peek) and as native notifications (optional).
- Dashboard: Overview, Accounts, Sessions, History (Swift Charts), Settings, Bu.
- App icon: `Resources/AppIcon.png` if present; otherwise a generated icon (Bu on the laptop above the island).

### Phase 6 — Testing 🟡
- 49 unit/integration tests (logic, parsers, SQLite, geometry, discovery with a fake HOME, AppModel with fake providers).
- Real test on the Mac: `--self-test` against the logged-in Team account (session 15%, weekly 3%, reset times coming from the server).
- Visual verification via `--snapshot` (the island renders itself; the terminal doesn't have the Screen Recording permission).
- **Missing**: automated UI tests (no Xcode/XCUITest), formal performance tests, Developer ID signing + notarization.

## Providers

| Provider | Source | Status | Cost |
|---|---|---|---|
| `ClaudeSubscriptionProvider` | `GET api.anthropic.com/api/oauth/usage` with Claude Code's OAuth token | ⚠️ **Undocumented** — same endpoint as Claude Code's `/usage` screen | Free |
| `ClaudeRateLimitHeaderProvider` | `anthropic-ratelimit-unified-{5h,7d}-{utilization,reset}` headers from a minimal call to `/v1/messages` (Haiku, 1 token) | ⚠️ **Undocumented** — technique from a multi-account zsh workflow | Uses a tiny bit of quota; cache ≥ 60 s |
| `RoutingSubscriptionProvider` | Claude Code login → usage endpoint; if its format changes → headers. `.token` file → headers. | — | — |
| `ClaudeAPIProvider` | Usage & Cost Analytics API (beta, documented): `/v1/organizations/analytics/usage` and `/cost` | Official | Free; requires an Admin API key |
| `ClaudeAccountDiscoveryProvider` | Local files + Keychain attributes | Read-only | — |

Rules: subscription and API never mix; no data → “unavailable”; nothing is simulated; reset time only if the provider reports it; always shows “Updated … ago”.

## Architectural decisions

1. **SPM instead of an Xcode project** — Xcode isn't installed. The `.app` is assembled by a script (Info.plist with `LSUIElement`, icon via `iconutil`, ad-hoc `codesign`).
2. **Swift Testing instead of XCTest** — XCTest doesn't ship with the Command Line Tools.
3. **We never refresh the Claude Code token.** Refreshing would rotate the refresh token and could log Claude Code out. Expired token → “Token expired — open Claude Code” state.
4. **Keychain reads via `/usr/bin/security`** — the same tool Claude Code uses to write the item, so the ACL already trusts it and the user doesn't get a prompt on every query.
5. **Fixed panel + click-through** instead of resizing the window: animations stay 100% in SwiftUI (no window “jumps”) and the rest of the screen stays clickable.
6. **A single SpriteKit scene** shared between the island modes; the stage changes position/size with the animation. The Bu page uses its own scene (an `SKScene` can only be in one view).
7. **Pure black background on the island** to blend in with the notch; native glass/material in the dashboard. (The macOS 26 Liquid Glass APIs require the 26 SDK, unavailable in the current CLT — we use `NSVisualEffectView`/materials.)
8. **Multi-account zsh workflow reimplemented in Swift** (no dependency on zsh/jq): same `.token` file convention, same headers. “Open Claude in this account” generates a `.command` that reads the `.token` file at runtime — the token never passes through the app's process.

## Problems found

- **Crash in the bundled app** when requesting notification permission: a callback closure inferred as `@MainActor` ran on a background queue → Swift 6 runtime trap. Fixed by using the `async` API. It only showed up in the `.app` (outside the bundle, notifications are disabled) — found by running the real bundle.
- **Floating-point bug in the thresholds**: `1 - 0.8 = 0.1999…` made “exactly 80%” red. Fixed with an epsilon; covered by a test.
- `SFProRounded-*` fonts don't exist for `SKLabelNode`; switched to the real system font name.
- `screencapture` without the Screen Recording permission in the terminal → created the `--snapshot` mode for visual inspection.

- **Island below the notch** (reported by the user): the window sat at Y=33 (below the menu bar) and on layer 3. Causes: `isFloatingPanel = true` resets `level` to `.floating`, and AppKit constrains windows out of the menu bar area. Fixed by setting `level` after `isFloatingPanel` and overriding `constrainFrameRect`. Verified via `CGWindowListCopyWindowInfo` (Y=0, layer 27) + regression test.

- **“Clunky” opening** (feedback): critically damped springs (opens in 0.62 s, closes in 0.5 s, no bounce), content enters with fade + blur + slight scale *after* the shape grows and exits quickly before it shrinks, Bu disappears/reappears during the transformation, layered shadow and a subtle “breathing” on hover. Verified frame by frame via `--snapshot`.
- **Clicking the island didn't open it** (reported): click-through relied only on global `mouseMoved` monitors, which may not fire over the menu bar → the panel kept ignoring the mouse and the click went to the menu bar. Now: cursor polling at 10 Hz + click handled in AppKit (local `leftMouseDown` monitor) in addition to the SwiftUI gesture. Diagnostics in `~/Library/Logs/BuddyIsland/island.log` (no secrets).

- **Expanded island buttons didn't respond** (reported): diagnostics showed clicks reaching the window but none reaching SwiftUI — a panel that never becomes *key* consumes every click as “first mouse”. The panel was changed to be able to become key only while expanded (`allowsKey`), but that was **not** the cause. Root cause: in `IslandView`, Bu's tap (`contentShape` + `onTapGesture`) came *after* `.position(...)`, which expands the view to the whole island — Bu's tap target covered everything and swallowed the button clicks. Fixed by applying the tap target before `.position`. Diagnosed with `--click-test` / `--click-test-min` (in-process synthetic clicks, no Accessibility needed): all 3 buttons confirmed.

## Agents (Claude Code) on the island

- Sessions read from `<configDir>/sessions/<pid>.json` every 3 s; `statusUpdatedAt` gives the “how long” in the state (`busy`/`shell` = working, `idle` = waiting).
- Title: `ai-title` (or `custom-title`) record from the transcript `projects/<encoded cwd>/<sessionId>.jsonl`, reading only the last 384 KB and cached by size; `last-prompt` becomes the tooltip.
- `AgentActivityTracker` (pure, tested): **Agent finished** alert only on observed working → idle transitions (with work time), and **Waiting for N min** reminders (5/15 by default, configurable). Agents already idle when the app opens don't trigger an alert.
- UI: one dot per agent in compact mode (pulsing orange / green), an “Agents” section on the expanded island with a live counter, new Bu lines, new columns on the Sessions page.

## Session actions, system and percentage

- **Open / End session** (island: buttons on hover, end requires a 2nd click “End?”; dashboard: Actions column with confirmation). Open walks up the process tree to the terminal app (Warp, Terminal, iTerm, editors) and activates it; in Terminal/iTerm2 it also selects the tab by TTY (AppleScript, `automation.apple-events` entitlement). End sends SIGTERM (and offers SIGKILL if it doesn't close within 3 s), only if the PID still belongs to a `claude` process (protection against PID reuse). The history stays saved (`claude --resume`).
- **“Stop” (interrupt the turn without closing) was not implemented**: Claude Code doesn't expose this to other processes (the peer socket only advertises `notify_idle`, `reply_across_default_dirs`, `artifact_yield`) and the effect of an external SIGINT couldn't be verified safely — a button that in practice ended the session would be misleading.
- **System card** on the expanded island (user request, extends the original V1 scope): used/total RAM, CPU and resident memory of Claude Code sessions. Sampled every 2.5 s only while the island is open.
- **Compact percentage = used** (same as Claude's `/usage`). It used to show the remaining amount (37% when usage was 63%), which was confusing. Option in Settings to switch back to remaining.
- **HTTP 429 on the usage endpoint** now falls back to the headers provider; authentication failures don't fall back (that would hide the real problem).
- Self-test hung (MainActor called with the main thread blocked) — fixed.

## Open source

- MIT license (`LICENSE`), `README.md` with a non-affiliation disclaimer regarding Anthropic, `CONTRIBUTING.md`, `SECURITY.md` (private reporting via GitHub Security Advisories), issue/PR templates and CI on GitHub Actions (`macos-15`: build, tests and the `.app` as an artifact). `Release` workflow: `v*` tag → tests → `.app` → `.zip` + SHA256 on GitHub Releases (arm64; ad-hoc signed app, not notarized — `xattr` instructions in the notes). `--demo` mode (fictional data, in-memory database) generates the screenshots in `docs/screenshots/en/` (English) and `docs/screenshots/pt/`.

## Easter egg 🥚

- A thank-you to Lucas Tomaz, the dev who helped with the multi-account workflow (`.token`) and the rate limit headers. On the first run on a Mac where the macOS user name or the Claude account name contains the word “Lucas”, Bu celebrates with “É o vibe codas, pai! 🎉” (Brazilian Portuguese for roughly “that's the vibe coder, dude!”) (3 times, ~40 s apart) and never again (`settings.easterEggShown`). `--easter-egg` forces the scene.
- **CI**: `build_app.sh` failed (exit 128) on a shallow checkout without tags — `git describe` + `pipefail`. Fixed with `|| true` and verified on a `--depth 1 --no-tags` clone.

## Localization (EN / pt-BR)

- Runtime localization with English source strings as keys (`L("…")`, `%@` args) and pt-BR tables (`L10n+UI.swift`, `L10n+Core.swift`); Bu's original Portuguese lines kept as `animadoPT`/`zenPT`/`sarcasticoPT`.
- **Settings → Language**: System / English / Português. *System* uses `Bundle.main.preferredLocalizations` (the app declares `en` + `pt-BR`, so macOS per-app language works; the test runner resolves to English, keeping tests deterministic).
- Live switching: island and dashboard roots are wrapped in `LanguageRoot` (`.id(language)`); the status-item menu is rebuilt.
- Chosen over `.lproj`/String Catalogs because extracting SwiftUI keys requires Xcode, which isn't available in this toolchain.
- `LocalizationTests` scans the sources and fails on any `L("…")` without a pt-BR entry or with mismatched placeholders.

## Opening a session in the right tab (Warp & co.)

- Terminal/iTerm2: AppleScript selects the tab by TTY.
- Apps without a tab API (Warp, verified live): Warp exposes no tab elements to Accessibility, but it exposes the **window title** (= active tab title, which Claude Code sets to the conversation title, e.g. `◐ Buddy Island para macOS`) and the **Tab → Switch to Next Tab** menu item. `AXTabFocuser` activates the app, raises a matching window if any, otherwise presses "Next Tab" and watches the title until it matches (normalized: letters/digits only, so `✳ teste1` matches "teste 1"), stopping after a full loop.
- Claude Code also reports a `waiting` status (blocked on the user); it now counts as "waiting for you".
- QA: `BuddyIsland --open-session <pid>`.

## In-app updates

- `UpdateController` checks `api.github.com/repos/Josealbertonp/buddy-island/releases/latest` 20 s after launch and then every 24 h (toggle in Settings → Updates; manual "Check for updates…" in the menu bar and Settings).
- `UpdateNotice.decide`: announce the first time a version is seen; if still not installed after 2 days, Bu reminds in the island at most once a day; "Skip this version" silences it.
- Install: download the release zip with URLSession (no quarantine attribute → no Gatekeeper prompt for updates), verify SHA-256 against `SHA256SUMS.txt`, `ditto -x`, check bundle id + `codesign --verify --deep --strict`, move the old app to the Trash, move the new one in place and relaunch. Falls back to opening the release page when the app can't replace itself (not an .app / not writable).
- Verified against the real v0.1.0 release assets (checksum, unzip, signature, bundle id).

## Multiple AI tools

- `AITool`: claude, codex, gemini, cursor. Sessions and accounts carry a tool (`Account.tool` is optional so older saved accounts decode as Claude).
- One mascot, Bu, for every AI: same shape and animations, colours per AI (`MascotSprites.palette(for:)`: original for Claude, light slate + green eyes for Codex, blue for Gemini, grey for Cursor). `MascotScene.setTool` swaps colours with a pop-in. `--mascot-sheet <png>` renders every colour/pose for design QA.
- Active AI (`AppModel.activeTool`): fixed choice in Bu settings, else the agent that most recently started working, else the most recent state change, else the primary account's tool. Drives the mascot, captions and the island's usage ring (`displayAccount`).
- Detection: Claude via its session files; others via `AgentProcessScanner` (libproc: name/argv/cwd/CPU). Node CLIs report "node", so argv[0]/argv[1] are checked. Working/idle from CPU with hysteresis (2 busy / 3 idle samples). Verified live with Cursor's `cursor-agent`.
- Codex (`CodexLocal`, from openai/codex source): rollouts in `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-*.jsonl`; rate limits from `token_count.rate_limits.primary/secondary` (`used_percent`, `window_minutes`, `resets_at` epoch; legacy `resets_in_seconds` and flat v0.40 fields handled); state from `task_started` vs `task_complete`/`turn_aborted`; title from `session_index.jsonl` or the first `user_message`. A Codex account (auth `localFiles`) is auto-added once if Codex is installed. **Not verified against a real Codex install** (not installed on the dev Mac) — fixtures follow the source.
- Gemini CLI: no local quota (in-memory only), so limits show as unavailable; titles from `~/.gemini/projects.json` → `tmp/<slug>/chats/session-*.jsonl` (`$set.summary` or first user message).

## Claude limits within Anthropic's terms

- Anthropic's Claude Code legal page reserves subscription OAuth for its own apps and forbids third parties to "collect, store, or intermediate" those tokens or route requests through them. So:
  - **Removed** the rate-limit-header provider (it made model calls with the subscription token, identifying as Claude Code).
  - **Default source: Claude Code's status line** (documented): Claude Code pipes `rate_limits.five_hour/seven_day` (`used_percentage`, `resets_at`) to the status-line command. Buddy Island registers itself (`BuddyIsland --statusline`, ~10 ms), stores the numbers per config dir (derived from `transcript_path`) in `~/Library/Application Support/BuddyIsland/claude-statusline.json` and prints `5h N% · 7d N%`. Install backs up `~/.claude/settings.json`, chains an existing status line, sets `refreshInterval: 60`; the path is re-written if the app moves. Verified live on a Team plan (numbers match the usage endpoint).
  - Limitation: data refreshes only while a Claude Code session is open (each reply / every 60 s); usage on claude.ai shows up on the next Claude Code reply. Last-known values are shown with their age.
  - The usage-endpoint reader stays as an **opt-in "login token" mode** with an explicit risk warning.
  - `.token` (setup-token) accounts: limits unavailable (no compliant source); still used to open Claude Code in that account.

## Rename: Claude Island → Buddy Island, Clawd → Bu

- Anthropic's terms forbid "Claude" in a third-party product name and Clawd is Anthropic's character, so the app is now **Buddy Island** (bundle id `dev.buddyisland.app`, repo `buddy-island`) and its mascot is **Bu**, an original pixel ghost (24×18; idle ×4, work ×4, panic ×4, sleep ×6 frames) designed in a Claude design canvas. Bu's frames already draw the laptop, sweat, "!!" and "Z", so the scene's old props were dropped; the 11 reactions map onto those four animations (`MascotSprites.grids(for:)`).
- `LegacyMigration` (one-time, idempotent): copies `~/Library/Application Support/ClaudeIsland` (renaming `claudeisland.sqlite*`), copies Admin API keys from the old Keychain service, quits the old app and moves `/Applications/Claude Island.app` to the Trash; the Claude Code status line is re-pointed to the new executable automatically.
- Apps on the old name can't self-update to the new bundle id (the updater checks it), so they open the release page instead; users download Buddy Island once.

## Next tasks

- [ ] Use the official logo: save it as `Resources/AppIcon.png` (1024×1024) and run the build.
- [ ] Test real mouse interaction (hover, click, collapse) on an external display without a notch.
- [ ] Map sessions opened via `claude-<account>` to the correct account (today they show up as “unidentified”).
- [ ] Developer ID signing + notarization; install to /Applications (required for “Open at login”).
- [ ] Install Xcode for UI tests (XCUITest) and Instruments (perf/energy).
- [ ] en-US localization.

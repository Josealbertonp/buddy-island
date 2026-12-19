# Buddy Island

> A native island in your MacBook's notch for keeping an eye on Claude accounts and agents, with Bu living inside.

[![CI](https://github.com/Josealbertonp/buddy-island/actions/workflows/ci.yml/badge.svg)](https://github.com/Josealbertonp/buddy-island/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<p align="center">
  <img src="docs/screenshots/en/hero-expanded.png" alt="Buddy Island open in the MacBook notch: accounts, live agents, system stats and Bu" width="100%">
</p>
<p align="center">
  <img src="docs/screenshots/en/hero-compact.png" alt="Compact island merged with the notch in the menu bar" width="100%">
</p>

Buddy Island is a **100% native** app (Swift 6, SwiftUI, AppKit and SpriteKit, no Electron) that turns the notch area into an interactive island:

- **Usage limits:** 5-hour session and weekly limit across multiple accounts (Pro, Max, Team, Enterprise), with a countdown to the reset.
- **Multiple AIs:** Claude Code, OpenAI Codex CLI, Gemini CLI and Cursor's agent CLI (`cursor-agent`, now also shipped as `grok`). Cursor keeps no usage limits on your Mac, so it shows its agents but no limit bars. The island follows the AI you're using right now — Bu, the mascot, changes colour to match it and the usage ring follows that AI. Codex's 5-hour and weekly limits are read from its local session files, with no extra login.
- **Claude Code agents:** a live list with each conversation's title and how long each one has been working or waiting, an alert when an agent finishes, and shortcuts to open or end the session.
- **Bu:** a pixel-art mascot that reacts to real usage. It works on its laptop, gets worried, panics, sleeps when the limit runs out and wakes up at the reset, with more than 150 lines across 3 personalities.
- **System:** RAM, CPU and memory used by Claude Code sessions.
- **Dashboard:** accounts, sessions, history with charts, alerts and settings.

## Screenshots

<p align="center">
  <img src="docs/screenshots/en/island-compact.png" alt="Compact island in the notch: Bu, agents and session usage" width="720"><br>
  <em>Compact mode: Bu, one dot per agent (orange = working, green = waiting) and session usage.</em>
</p>

<p align="center">
  <img src="docs/screenshots/en/island-expanded.png" alt="Expanded island with accounts, agents and system" width="720"><br>
  <em>Expanded island: limits for each account, live agents, RAM and CPU.</em>
</p>

<p align="center">
  <img src="docs/screenshots/en/island-agent-done.png" alt="Alert for an agent that finished" width="720"><br>
  <em>Bu lets you know when an agent finishes and is waiting for you.</em>
</p>

| Dashboard | Sessions |
|---|---|
| ![Dashboard](docs/screenshots/en/dashboard.png) | ![Sessions](docs/screenshots/en/sessions.png) |

<sub>Screenshots generated with fictional data: `BuddyIsland --demo --snapshot <folder>`.</sub>

## Download

Get the latest version from **[Releases](https://github.com/Josealbertonp/buddy-island/releases/latest)**: unzip the `.zip` and drag **Buddy Island.app** to **Applications**.

> The app is not notarized by Apple yet, so macOS blocks the first launch. To allow it, run
> `xattr -dr com.apple.quarantine "/Applications/Buddy Island.app"`
> or open **System Settings → Privacy & Security → Open Anyway**.

Requires Apple Silicon (every MacBook with a notch is Apple Silicon).

## Languages

The interface is available in **English** and **Brazilian Portuguese** — including Bu's lines. Pick it in **Settings → Language** (*System* follows the language macOS uses for the app, which you can also set per app in **System Settings → General → Language & Region**). Switching is instant, no restart needed.

<p align="center"><img src="docs/screenshots/pt/island-expanded.png" alt="Island in Portuguese" width="520"></p>

Want to add a language? See [CONTRIBUTING.md](CONTRIBUTING.md#localization).

### Updates

Buddy Island checks GitHub Releases once a day. When a new version is out, Bu announces it in the island with an **Update** button: the app downloads it, verifies it (SHA-256 + code signature) and restarts by itself. If you haven't updated after 2 days, Bu reminds you (at most once a day). You can also use **Check for updates…** in the menu bar, or **Settings → Updates** (where you can turn automatic checks off or skip a version).

## Requirements

- macOS 14 Sonoma or later (designed for MacBooks with a notch, but also works on displays without one)
- Swift 6 (the Command Line Tools are enough; Xcode is optional)
- Claude Code installed and logged in, to monitor subscriptions and agents

## Build from source

```bash
git clone https://github.com/Josealbertonp/buddy-island.git
cd buddy-island
swift test                       # runs the test suite
Scripts/build_app.sh release     # produces build/Buddy Island.app
open "build/Buddy Island.app"
```

The app is signed locally (ad-hoc). To use it on other Macs, sign it with a Developer ID identity and notarize it.

### App icon

- `Resources/AppIcon.png` (1024×1024), if present, becomes the app icon. Otherwise one is generated at build time (Bu at its laptop).

## How it works

| Data | Source | Notes |
|---|---|---|
| Claude subscription usage (5h / 7d) | **Claude Code's status line** (official): Claude Code sends `rate_limits` to its status-line command; Buddy Island registers itself as that command and never touches your login | Click **Connect to Claude Code** once (your `settings.json` is backed up; an existing status line keeps working). Updates while Claude Code is open |
| Codex usage (5h / weekly) | Codex CLI's own local session files | No login needed |
| API usage (tokens and cost) | [Usage & Cost Analytics API](https://platform.claude.com/docs/en/manage-claude/usage-cost-analytics-api) | Official; requires an Admin API key |
| Agents | `~/.claude/sessions/*.json` + `ai-title` from the history | Read-only |

When there's no data, the app shows "unavailable". Nothing is simulated, and reset times are never made up. Architecture details, decisions and the roadmap are in [DEVELOPMENT.md](DEVELOPMENT.md).

### Optional permissions

| Permission | What for |
|---|---|
| Notifications | Native macOS alerts |
| Automation (Terminal/iTerm) | Select the exact tab when you click "Open" on a session |
| Accessibility | Select the tab in terminals without AppleScript (Warp, Ghostty…) |

### Anthropic's terms

Anthropic reserves Claude subscription credentials (OAuth) for its own apps. Buddy Island **never reads your Claude login**: limits come only from the data Claude Code sends to its status line, a documented Claude Code feature. That's why they refresh while Claude Code is open.

## Privacy & security

- **Read-only:** no Claude Code file is modified.
- **Tokens:** read from the Keychain only at query time. They are not copied, stored or logged, and are never refreshed by the app.
- **Admin API keys:** stored in the macOS Keychain.
- **Local data:** all history lives in a local SQLite database in `~/Library/Application Support/BuddyIsland/`. There is no telemetry.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

Buddy Island is an **independent, unofficial** project. It is not affiliated with, endorsed or sponsored by Anthropic. "Claude" and "Claude Code" are trademarks of Anthropic, PBC, used here only to identify the services the app works with. Bu and the other mascots are original characters. The app uses undocumented endpoints that may change or stop working at any time.

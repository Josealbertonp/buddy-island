# Claude Island

> A native island in your MacBook's notch for keeping an eye on Claude accounts and agents, with Clawd living inside.

[![CI](https://github.com/Josealbertonp/claude-island/actions/workflows/ci.yml/badge.svg)](https://github.com/Josealbertonp/claude-island/actions/workflows/ci.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-black)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

<p align="center">
  <img src="docs/screenshots/en/hero-expanded.png" alt="Claude Island open in the MacBook notch: accounts, live agents, system stats and Clawd" width="100%">
</p>
<p align="center">
  <img src="docs/screenshots/en/hero-compact.png" alt="Compact island merged with the notch in the menu bar" width="100%">
</p>

Claude Island is a **100% native** app (Swift 6, SwiftUI, AppKit and SpriteKit, no Electron) that turns the notch area into an interactive island:

- **Usage limits:** 5-hour session and weekly limit across multiple accounts (Pro, Max, Team, Enterprise), with a countdown to the reset.
- **Multiple AIs:** Claude Code, OpenAI Codex CLI, Gemini CLI and Cursor's agent. The island follows the AI you're using right now — its mascot (Clawd, Codi, Gemi or Cursy, all animated) and its usage ring switch automatically. Codex's 5-hour and weekly limits are read from its local session files, with no extra login.
- **Claude Code agents:** a live list with each conversation's title and how long each one has been working or waiting, an alert when an agent finishes, and shortcuts to open or end the session.
- **Clawd:** a pixel-art mascot that reacts to real usage. It works on its laptop, gets worried, panics, sleeps when the limit runs out and wakes up at the reset, with more than 150 lines across 3 personalities.
- **System:** RAM, CPU and memory used by Claude Code sessions.
- **Dashboard:** accounts, sessions, history with charts, alerts and settings.

## Screenshots

<p align="center">
  <img src="docs/screenshots/en/island-compact.png" alt="Compact island in the notch: Clawd, agents and session usage" width="720"><br>
  <em>Compact mode: Clawd, one dot per agent (orange = working, green = waiting) and session usage.</em>
</p>

<p align="center">
  <img src="docs/screenshots/en/island-expanded.png" alt="Expanded island with accounts, agents and system" width="720"><br>
  <em>Expanded island: limits for each account, live agents, RAM and CPU.</em>
</p>

<p align="center">
  <img src="docs/screenshots/en/island-agent-done.png" alt="Alert for an agent that finished" width="720"><br>
  <em>Clawd lets you know when an agent finishes and is waiting for you.</em>
</p>

| Dashboard | Sessions |
|---|---|
| ![Dashboard](docs/screenshots/en/dashboard.png) | ![Sessions](docs/screenshots/en/sessions.png) |

<sub>Screenshots generated with fictional data: `ClaudeIsland --demo --snapshot <folder>`.</sub>

## Download

Get the latest version from **[Releases](https://github.com/Josealbertonp/claude-island/releases/latest)**: unzip the `.zip` and drag **Claude Island.app** to **Applications**.

> The app is not notarized by Apple yet, so macOS blocks the first launch. To allow it, run
> `xattr -dr com.apple.quarantine "/Applications/Claude Island.app"`
> or open **System Settings → Privacy & Security → Open Anyway**.

Requires Apple Silicon (every MacBook with a notch is Apple Silicon).

## Languages

The interface is available in **English** and **Brazilian Portuguese** — including Clawd's lines. Pick it in **Settings → Language** (*System* follows the language macOS uses for the app, which you can also set per app in **System Settings → General → Language & Region**). Switching is instant, no restart needed.

<p align="center"><img src="docs/screenshots/pt/island-expanded.png" alt="Island in Portuguese" width="520"></p>

Want to add a language? See [CONTRIBUTING.md](CONTRIBUTING.md#localization).

### Updates

Claude Island checks GitHub Releases once a day. When a new version is out, Clawd announces it in the island with an **Update** button: the app downloads it, verifies it (SHA-256 + code signature) and restarts by itself. If you haven't updated after 2 days, Clawd reminds you (at most once a day). You can also use **Check for updates…** in the menu bar, or **Settings → Updates** (where you can turn automatic checks off or skip a version).

## Requirements

- macOS 14 Sonoma or later (designed for MacBooks with a notch, but also works on displays without one)
- Swift 6 (the Command Line Tools are enough; Xcode is optional)
- Claude Code installed and logged in, to monitor subscriptions and agents

## Build from source

```bash
git clone https://github.com/Josealbertonp/claude-island.git
cd claude-island
swift test                       # runs the test suite
Scripts/build_app.sh release     # produces build/Claude Island.app
open "build/Claude Island.app"
```

The app is signed locally (ad-hoc). To use it on other Macs, sign it with a Developer ID identity and notarize it.

### Icon and Clawd artwork

- `Resources/AppIcon.png` (1024×1024), if present, becomes the app icon. Without it, an icon is generated during the build.
- PNGs in `Resources/Clawd/<State>/` (for example `Idle/`, `Walking/`) replace the sprites drawn in code.

## How it works

| Data | Source | Notes |
|---|---|---|
| Claude subscription usage (5h / 7d) | **Claude Code's status line** (official): Claude Code sends `rate_limits` to its status-line command; Claude Island registers itself as that command and never touches your login | Click **Connect to Claude Code** once (your `settings.json` is backed up; an existing status line keeps working). Updates while Claude Code is open |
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

Anthropic reserves Claude subscription credentials (OAuth) for its own apps. By default Claude Island **never reads your Claude login**: limits come from Claude Code's documented status-line data. An optional *login token* mode (Settings → Claude usage) reads the token to call an undocumented endpoint; it's off by default, shows a warning, and may go against Anthropic's terms — use it at your own risk.

## Privacy & security

- **Read-only:** no Claude Code file is modified.
- **Tokens:** read from the Keychain only at query time. They are not copied, stored or logged, and are never refreshed by the app.
- **Admin API keys:** stored in the macOS Keychain.
- **Local data:** all history lives in a local SQLite database in `~/Library/Application Support/ClaudeIsland/`. There is no telemetry.

To report a vulnerability, see [SECURITY.md](SECURITY.md).

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md).

## Disclaimer

Claude Island is an **independent, unofficial** project. It is not affiliated with, endorsed or sponsored by Anthropic. "Claude", "Claude Code" and the Clawd character are trademarks of Anthropic, PBC, used here only to identify the services the app integrates with. The app uses undocumented endpoints that may change or stop working at any time.

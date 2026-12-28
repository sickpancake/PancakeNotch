<div align="center">
  <img src="site/assets/apple-touch-icon.png" alt="PancakeNotch app icon" width="88" />
  <h1>PancakeNotch</h1>
  <p><strong>Turn the top of your Mac's screen into a lightweight, modular Dynamic Island.</strong></p>

  <p>
    <a href="https://github.com/sickpancake/PancakeNotch/actions/workflows/ci.yml"><img src="https://github.com/sickpancake/PancakeNotch/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
    <a href="https://github.com/sickpancake/PancakeNotch/releases/latest"><img src="https://img.shields.io/github/v/release/sickpancake/PancakeNotch?label=release" alt="Latest release" /></a>
    <img src="https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6" />
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0-blue.svg" alt="GPL-3.0 License" /></a>
  </p>

  <p>
    <a href="https://sickpancake.github.io/PancakeNotch/">Website</a> &middot;
    <a href="https://github.com/sickpancake/PancakeNotch/releases/latest">Download</a> &middot;
    <a href="https://sickpancake.github.io/PancakeNotch/help/">Help Center</a> &middot;
    <a href="CHANGELOG.md">Changelog</a> &middot;
    <a href="https://github.com/sickpancake/PancakeNotch/issues">Issues</a>
  </p>

  <br />
  <img src="site/assets/og.jpg" alt="PancakeNotch showing Now Playing in the expanded notch" width="760" />
</div>

<br />

> **Status: Beta.** Download the latest build from the [website](https://sickpancake.github.io/PancakeNotch/) or [GitHub Releases](https://github.com/sickpancake/PancakeNotch/releases/latest). Bug reports and feedback are welcome in [Issues](https://github.com/sickpancake/PancakeNotch/issues).

---

## Highlights

- **Lightweight by contract:** `< 50 MB` idle memory, `< 100 MB` peak, and `~0%` idle CPU — enforced in CI with `footprint` checks.
- **Native & minimal dependencies:** Written in Swift 6, SwiftUI, and AppKit with only two third-party dependencies ([Sparkle](https://sparkle-project.org) and [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)).
- **Accessible & keyboard-first:** Monochrome UI, full VoiceOver labels, Reduce Motion support, global toggle shortcut, and `0`–`9` module switching.
- **Local-first privacy:** No account, no analytics, no telemetry, and no PancakeNotch backend.

## Modules

| Module | What it does |
| --- | --- |
| **Now Playing** | Shows album art and sound bars (with optional audio-reactive bars) beside the notch. Expand to play/pause, skip, scrub, shuffle, and repeat for any media app. |
| **Shelf & Convert** | Drag files, images, links, or text onto the notch to stage, pin, share, or AirDrop later. Supports `⌘V` paste, optional clipboard history (skipping passwords and copied API keys), automatic screenshot capture, and local file conversion (images, PDFs, audio, video, GIFs, and text) in an isolated helper process. |
| **Agents** | Monitors local AI coding agents (Claude Code, Codex, Cursor, Devin CLI/app) and cloud agents (Devin cloud, Grok Build cloud agents, GitHub Copilot). Shows live status, git diff summaries on completion, PR check states, inline Allow/Deny permission prompts, and Stop/Archive controls for Devin cloud sessions. |
| **AI Usage** | Tracks plan limits, token counts, estimated API value, and Devin ACUs over today, 7-day, and 30-day windows, with an optional compact gauge beside the notch and support for connecting an AI Usage hub. |
| **Timer & Stopwatch** | Runs multiple named countdown timers with color-shifting progress rings beside the notch, plus a stopwatch with laps. Keeps accurate time across sleep and restarts. |
| **Keep Awake** | Keeps your Mac awake manually or automatically while AI agents work or files convert, with low-battery auto-stop and plug-in reminders. |
| **Notes** | Quick plain-text notes in the notch with auto-save, pinning, highlighted `⌘F` search, live word/character counts, and drag-and-drop `.txt`/`.md` import. |
| **Calendar** | Connect Apple Calendar, switch between Up Next, Timeline and Week, read event details, count down to meetings, join calls and add events. Off by default. |
| **GitHub** | Shows review requests, your pull requests with checks and review state, and assigned or mentioned issues, using the GitHub CLI's sign-in. Re-run failed checks from the notch. Off by default. |
| **Home & Library** | Arrange small, medium, and large module widgets (plus clipboard, clock, battery, and stats) across up to three Home pages. Browse, search, and favorite modules from the Library. |

The **PancakeNotch window** provides an overview, the Home layout editor, module settings, local statistics (listening/watching, usage, and app memory), interactive hands-on Learn lessons, and built-in Help.

*Planned: AirPods / Bluetooth, and more.*

## Requirements

- An Apple Silicon Mac running macOS 15 Sequoia or later

On a MacBook with a hardware notch, PancakeNotch uses the camera cutout. On other Macs it draws a slim virtual notch at the top center of the screen.

## Installation

PancakeNotch is not notarized by Apple yet (notarization requires a paid Apple Developer account), so macOS Gatekeeper will prompt once on first launch:

1. Download [`PancakeNotch.zip`](https://github.com/sickpancake/PancakeNotch/releases/latest/download/PancakeNotch.zip), unzip it, and move **PancakeNotch.app** to **Applications**.
2. Open **PancakeNotch.app**. When macOS says it cannot verify the developer, click **Done**.
3. Open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to PancakeNotch.
4. Confirm to launch. You only need to do this once.

After setup, PancakeNotch checks for signed updates once a day via Sparkle and asks before installing. If you run into trouble, see the in-app **Help** page or the [Help Center](https://sickpancake.github.io/PancakeNotch/help/).

## Building from Source

Only Apple's Command Line Tools are required — Xcode is not needed.

```sh
# Install Command Line Tools if you haven't already
xcode-select --install

# Clone the repository
git clone https://github.com/sickpancake/PancakeNotch.git
cd PancakeNotch

# Run tests
./scripts/swift.sh test

# Build and launch the app bundle (build/PancakeNotch.app)
./scripts/build-app.sh
open build/PancakeNotch.app

# Verify idle memory stays within the 50 MiB budget
./scripts/check-memory.sh
```

On a Mac without a hardware notch, the app uses its menu-bar-sized virtual notch automatically. Debug builds also keep the older fixed-size simulation for tests that need it:

```sh
PANCAKENOTCH_INTERNAL_TESTING=1 ./scripts/build-app.sh debug
PANCAKENOTCH_SIMULATE_NOTCH=1 build/PancakeNotch.app/Contents/MacOS/PancakeNotch
```

## Architecture

PancakeNotch is structured as a modular Swift Package (`Package.swift`):

| Component | Path | Responsibility |
| --- | --- | --- |
| **App Shell** | `Sources/PancakeNotch/` | App delegate, notch panel window controllers, companion window, and settings |
| **Notch Core** | `Sources/NotchCore/` | Notch geometry state machine, compact ear allocator, Home layout, and shared UI primitives |
| **Modules** | `Sources/Module*/` & `Sources/*Core/` | Feature modules (`NowPlaying`, `Shelf`, `Agents`, `Timer`, `KeepAwake`, `Notes`) split into headless cores and SwiftUI views |
| **Hook Helper** | `Sources/AgentHook/` | Minimal C executable (`pancakenotch-hook`) for millisecond-startup AI agent hook notifications |
| **Convert Helper** | `Sources/ConvertHelper/`, `ConvertEngine/`, `ConvertKit/` | Per-job conversion executable (`pancakenotch-convert`) so media frameworks never inflate main-app idle memory |
| **Support Targets** | `Sources/Stats/`, `FileWatching/`, `HotKey/`, `Learn/` | Local SQLite statistics, FSEvents/kqueue file watching (no polling), global shortcuts, and interactive lessons |
| **Website & Help** | `site/`, `web/` | Static website and Help Center published to GitHub Pages |

## Privacy

- **Local-first by default:** No PancakeNotch account, no analytics, and no telemetry. Local usage and media statistics are stored in SQLite on your Mac for 90 days and can be cleared anytime from **Statistics**.
- **Update checks:** PancakeNotch checks its signed Sparkle feed once a day (can be disabled in **General**).
- **Local AI tools:** Claude limits are read from local files. When you open **AI Usage**, PancakeNotch asks your installed Codex CLI for current plan limits (Codex contacts OpenAI using its own sign-in) and reads Codex's sign-in metadata (email, plan, sign-in type). PancakeNotch never stores or transmits third-party tokens.
- **Optional cloud accounts:** PancakeNotch has no server of its own. If you connect **Devin cloud**, **Grok Build cloud agents** (formerly Cursor's), or **GitHub Copilot** with a key, that key is stored only in your Mac's Keychain and sent directly to that provider. Requests are read-only, except stopping (sleeping) or archiving a Devin cloud session when you click **Stop** or **Archive**.
- **GitHub module (off by default):** While it's on, PancakeNotch asks your installed GitHub CLI for your pull requests and issues about every 5 minutes, and when your Mac wakes, you switch to PancakeNotch, or you open the notch or GitHub's settings. The CLI uses its own sign-in and PancakeNotch never sees its token. The only change it can make is re-running failed checks when you click **Re-run**.
- **CLI-backed cloud agents:** If you enable **GitHub Copilot** without a key, PancakeNotch invokes your installed `gh agent-task list` and `gh pr checks`; the GitHub CLI uses its own sign-in and PancakeNotch never sees its token.
- **AI Usage hubs:** If you connect a usage hub, PancakeNotch queries only that configured endpoint for linked accounts and quotas; any hub key is stored in Keychain and sent only to that endpoint.

## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request — it covers the project's memory budget, no-polling rule, Swift 6 concurrency requirements, accessibility guidelines, and release process.

## Acknowledgments

- Inspired by [boring.notch](https://github.com/TheBoredTeam/boring.notch), [Atoll](https://github.com/Ebullioscopic/Atoll), [MewNotch](https://github.com/monuk7735/mew-notch), [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit), and [NotchDrop](https://github.com/Lakr233/NotchDrop).
- **Now Playing** uses [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) by Jonas van den Berg (BSD 3-Clause; vendored in `Vendor/mediaremote-adapter` with its [LICENSE](Vendor/mediaremote-adapter/LICENSE)).
- **Updates** use [Sparkle](https://sparkle-project.org) (MIT).

## License

Licensed under [GPL-3.0](LICENSE). PancakeNotch is free software and must stay free.

# Contributing to PancakeNotch

Thanks for helping! A few ground rules keep the app small and fast.

## Before you start

- For bigger changes or new features, open an issue first to discuss the direction.
- For anything bigger than a bug fix, open an issue before writing code.

## Setup

Only the Command Line Tools are required (`xcode-select --install`). Xcode works too but is not needed, and please don't commit an `.xcodeproj`.

```sh
./scripts/swift.sh test
./scripts/build-app.sh debug
./scripts/check-memory.sh
```

## Rules

- **Memory budget:** < 50 MB idle, < 100 MB peak. CI fails if idle memory goes over.
- **No polling.** Use notifications, callbacks, or async streams. Idle CPU should be ~0%. The only
  repeating work allowed is the song's progress while the notch is open, the Statistics page's live
  readings while it's on screen, the opt-in "Follow the music" sound bars while music plays, and
  Sparkle's once-a-day update check.
- **No new dependencies** without discussing it in an issue first (why Apple frameworks aren't enough).
  Today there are two: [Sparkle](https://sparkle-project.org) for updates and mediaremote-adapter for Now Playing.
- **No network calls** other than the update check.
- **Swift 6 strict concurrency**, macOS 15+ APIs (gate newer ones with `#available`).
- **Monochrome UI**, VoiceOver labels on every control, respect Reduce Motion.
- User-facing strings use `String(localized:)`.

## Pull requests

- Keep PRs focused, with tests for logic (geometry, state, storage).
- Describe how you tested on a real notched Mac if your change touches the UI.
- By contributing you agree your work is licensed under GPL-3.0.

## Website and help

The website lives in `site/` (plain HTML, CSS and a little JavaScript, no external requests) and
`web/`, and publishes to GitHub Pages when it changes on `main`. Help has a page per topic: the
words are in `site/help-src/<group>/<page>.html`, and `site/help-src/pages.json` lists the groups and
pages in order. `scripts/build-help.mjs` (run by `scripts/build-site.sh`) adds the sidebar, breadcrumbs
and search. Link to another part of Help with `href="#its-id"`; the script finds the page. The app opens
`help/#<id>`, so keep those ids: the build stops if one is missing or a link is broken.

## Releases (maintainers)

1. Add a `## X.Y.Z` section to `CHANGELOG.md`. Write it for people using the app: it becomes the
   update window's text and the GitHub Release notes. Merge it in a pull request of its own, without
   website changes: GitHub Pages keeps one deploy per commit, so if merging it updates the website,
   the release's own website update is dropped and the site keeps the older update feed. Name its
   branch `release/vX.Y.Z`: that pull request runs the Benchmark (launch time, memory, CPU and
   download size against the last release; the table is on the run's summary page). Other pull
   requests skip it, and it can also be run by hand from Actions › Benchmark.
2. Push a `vX.Y.Z` tag on that commit on `main`. The Release workflow tests and builds the app, then
   waits for you.
3. Approve it: open the run (Actions › Release) and choose **Review deployments › release ›
   Approve and deploy**. Only then does it sign, check the signed release (signatures, privacy,
   memory), publish the GitHub Release and update the website's feed. The last job checks the
   website really serves the new feed; if it fails, its message says how to fix it.

The workflow's steps are scripts you can read: `build-app.sh`, then `sign-release.sh` (the only one
that sees the keys), then `check-release.sh`. Every pull request that changes the app or
`CHANGELOG.md` runs them with throwaway keys (the `release-dry-run` CI job), so problems show up
before release day. Pull requests that change only docs, Help or the website skip the Mac checks.

Signing keys are made once with `./scripts/make-signing-keys.sh` and never committed. They live in
two places only: the `release` environment's secrets on GitHub (Settings › Environments › release,
which also requires your approval and allows only `v*` tags), and the maintainer's encrypted backup.
The update key can't be replaced: installed copies only accept updates signed with it.

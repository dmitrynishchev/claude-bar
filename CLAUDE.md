# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Native macOS menu-bar app (pure SwiftUI, no Xcode project; one dependency — **Sparkle** for auto-updates) that shows the **real Claude subscription limits** — the same numbers as `/usage` in Claude Code — plus active Claude Code sessions. Swift Package + a build script that assembles the `.app`.

## Commands

```bash
swift build                 # debug build
swift test                  # run all unit tests
swift test --filter ThresholdTests           # one test class
swift test --filter ThresholdTests/testFiresEachThresholdOnce   # one test
./build-app.sh              # release build → ClaudeBar.app (ad-hoc signed, Sparkle embedded)
./build-dmg.sh              # package ClaudeBar.app → ClaudeBar.dmg for distribution
./release.sh 1.1.0          # bump version, build DMG, EdDSA-sign, generate appcast.xml
open ClaudeBar.app          # launch (lives in menu bar, no Dock icon)
```

Running under `swift run` works for dev, **but notifications require the signed `.app`** (see below), so verify notification-related changes via `./build-app.sh && open ClaudeBar.app`.

Inspect what the running app cached (statuses aren't persisted, snapshot + threshold state are):
```bash
plutil -p ~/Library/Preferences/com.dnishchev.claudebar.plist
```

## Data flow (the big picture)

`UsageModel` (@MainActor @Observable singleton `.shared`) is the hub. `AppDelegate.applicationDidFinishLaunching` calls `start()` so background polling runs from launch — **not** from `.task` on the popover, because with `.menuBarExtraStyle(.window)` the popover content is created lazily on first click.

Polling: `Timer` at 60s background, 10s while popover open (`setPopoverOpen`). Each cycle:
1. `UsageClient.fetch()` — Keychain token → HTTP → `UsageClient.parse` (pure, tested on a saved fixture).
2. On success: cache snapshot to `UserDefaults`, run `ThresholdEngine.evaluate`, fire `Notifier`.
3. `SessionScanner.scan()` (off-main) — always runs, best-effort.

On any error the last good snapshot stays visible; `status` drives banners/inline hints. `UsageStatus` distinguishes `offline` / `rateLimited` (429) / `unauthorized` (401) / `noCredentials` — only the last two get a popover banner; transient ones surface as a small `· offline`/`· rate limited` next to the refresh control.

## Non-obvious constraints (read before editing)

- **API schema is unofficial.** The source of truth is the `limits` array in the response (kind: `session` / `weekly_all` / `weekly_scoped`), NOT the legacy `five_hour`/`seven_day_opus` blocks. The real captured schema is documented at the top of `UsageClient.swift`, with a fixture at `Tests/ClaudeBarTests/Fixtures/usage_response.json`. Parser must stay tolerant (all fields optional, extra fields ignored, missing → not a crash). The UI renders `limits` dynamically — do not hardcode three bars.
- **Token is read-only. Never refresh it.** Claude Code owns the OAuth refresh; a competing refresh can invalidate its session. 401 → show stale state, never re-auth.
- **`resets_at` jitters by sub-second between requests.** `ThresholdEngine.windowKey` rounds it to the minute to get a stable window id — keying thresholds/reset-detection on the raw string fires the "limit reset" notification every poll. Don't revert to the raw string.
- **Notifications need the `.app` bundle + ad-hoc signature.** `UNUserNotificationCenter` is silent from a bare executable. `build-app.sh` does `codesign -s -`.
- **Sparkle: sign the app WITHOUT `--deep`.** Sparkle's framework + its XPC ship already ad-hoc signed; `--deep` re-signs them and strips XPC entitlements (breaks updates). `build-app.sh` links with `-rpath @executable_path/../Frameworks`, `ditto`s `Sparkle.framework` into `Contents/Frameworks/`, then `codesign --force --sign -` (no `--deep`, no `-o runtime` — hardened-runtime Library Validation refuses to load an ad-hoc framework with no Team ID). Verify with `codesign --verify --deep --strict`.
- **The EdDSA private key lives in the login Keychain — back it up, it's unrecoverable.** Generated once by Sparkle's `generate_keys`; the matching `SUPublicEDKey` is in `Info.plist`. Lose the private key and you can't sign updates existing users will accept (they'd have to manually re-download). Export a backup: `generate_keys -x sparkle_private_key.txt` (keep it out of the repo).
- **Appcast must live on `main`.** `SUFeedURL` points at `raw.githubusercontent.com/.../main/appcast.xml`. `release.sh` regenerates `appcast.xml` (single `<item>` = latest version, EdDSA-signed) and it must be committed to `main` + the DMG uploaded to the matching GitHub Release tag, or Sparkle sees no update.
- **Menu-bar label: `Text` renders SF Symbols only.** A custom `Image(nsImage:)` does NOT render inside `Text` interpolation, and `Label` collapses to icon-only. Use an `HStack { Image; Text }` (see `ClaudeBarApp.swift`). Icon is `Resources/MenuBarIcon.pdf` as a template image (auto-tints by threshold color).
- **SwiftPM resource bundle placement.** `build-app.sh` copies `ClaudeBar_ClaudeBar.bundle` into `Contents/Resources/` (not `MacOS/`) — `Bundle.module` finds it via `Bundle.main.resourceURL` and `codesign` signs the nested bundle correctly.
- **Self-inflicted 429s.** The usage endpoint rate-limits aggressive polling; a burst of manual `curl` + rebuilds during dev will trip it. Normal 60s/10s cadence does not. Don't diagnose "offline" as a code bug before checking for 429.

## Pure logic is unit-tested; keep it that way

`UsageClient.parse`, `ThresholdEngine.evaluate`, `ClaudeDate.ago`, and `SessionScanner.parseEtime` are pure and covered. Threshold/window logic and etime parsing are the easy-to-break spots — add a case rather than eyeballing.

# Coda

A native Mac menu bar app plus Mac and iPhone widgets that show how much of your **Claude** subscription limits you have left: the **5-hour session** window and the **weekly** window. Model-specific weekly limits (Opus / Sonnet) and extra usage are shown too, when your plan reports them.

Coda is built with Swift 6, SwiftUI, AppKit (`NSStatusItem` / `NSPopover`) and WidgetKit, with no third-party dependencies. Its structure follows [Geodesic](https://github.com/Rubyadvice/Geodesic), the Gemini quota monitor.

## What you see

- **Menu bar**: the Coda mark with percentages left, e.g. `72% · 54%`. You can choose **Both**, **Lowest**, **5h**, **Weekly** or icon only, and swap the mark for a dual-ring gauge (outer = 5-hour session, inner = weekly) or a single ring in Settings.
- **Popover**: reset countdowns, an even-pace marker and a `±% pace` pill for each window, model limits, extra usage, settings and Launch at Login.
- **Widgets**: small and medium widgets on Mac and iPhone. On the iPhone Lock Screen there are also circular, rectangular and inline widgets. They support light, dark and tinted / clear modes.
- **Colours**: Claude clay while you have plenty left, amber below 50% and red below 20%.

## Download

The quickest way to try Coda on a Mac is the ready-made build on the [coda-preview release](https://github.com/Rubyadvice/Coda/releases/tag/coda-preview). It's ad-hoc signed, so after the first launch you need to allow it under System Settings › Privacy & Security › Open Anyway. iPhone sync and widgets need a build you sign yourself in Xcode (see below).

## Where the numbers come from

Only the Mac fetches usage. The iPhone never needs your Claude login: the Mac pushes a ~600-byte snapshot through iCloud key-value storage, just like Geodesic.

1. **Claude usage API (main source).** `GET https://api.anthropic.com/api/oauth/usage` is the endpoint behind Claude Code's `/usage` screen. Coda signs the request with the login Claude Code already saved on your Mac, either the `Claude Code-credentials` Keychain item or `~/.claude/.credentials.json`. The call costs no tokens.
   - The endpoint is **undocumented**, so Anthropic could change it without notice. If it fails, Coda falls back to source 2 and shows a warning in the popover.
   - Coda **only reads** the saved login. It never refreshes the token itself: Claude Code's refresh token is single-use, so spending it would sign Claude Code out. If the saved token has expired, run any `claude` command and Coda will pick up the new one.
2. **Claude Code status line (instant updates, officially documented).** After every reply, Claude Code passes `rate_limits.five_hour` and `rate_limits.seven_day` to its [status line command](https://code.claude.com/docs/en/statusline) (Pro / Max only). `Scripts/coda-statusline.sh` saves that payload to `~/.claude/coda/statusline.json` and posts the Darwin notification `dev.evan.coda.statusline`, and Coda updates within a second. This is the same trick as Geodesic's `geodesic-refresh.sh`.

Coda also refreshes on a timer (2 / 5 / 15 min, or manual), when the Mac wakes, when you open the popover, and right after each window resets.

## Set up the status line hook (optional, recommended)

In Coda's popover, click **Install Hook** and then **Copy settings.json Snippet**, and add the snippet to `~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "~/.claude/coda/coda-statusline.sh"
}
```

Already have a status line? Pass it as arguments and Coda forwards the payload to it:

```json
"command": "~/.claude/coda/coda-statusline.sh ~/.claude/my-statusline.sh"
```

## Build, test and install

```bash
# Core model + parsing tests (runs on macOS or Linux)
swift test

# Needs XcodeGen: brew install xcodegen
# Generates Coda.xcodeproj, builds Coda.app + its widget, installs to ~/Applications/Coda.app
./Scripts/bundle_app.sh
open ~/Applications/Coda.app

# iPhone: generate the project, then run the CodaIOS scheme on your device from Xcode
xcodegen generate && open Coda.xcodeproj

# Re-render the Mac and iPhone app icons from the vector mark in Sources/Coda/Views/CodaGlyph.swift
./Scripts/generate_icons.sh
```

Before the first device build, check the following in the Apple Developer portal or in Xcode's Signing & Capabilities:

- the App Group `group.dev.evan.coda`
- iCloud key-value storage for `dev.evan.coda`

Both are needed on all four targets. Your Mac and iPhone must be signed in to the same Apple Account.

## Layout

| Path | What it is |
| --- | --- |
| `Sources/CodaCore` | Usage models, API / status line / credentials parsing (Foundation only, unit-tested) |
| `Sources/Shared` | iCloud + App Group sync store, colour theme, ring and bar views |
| `Sources/Coda` | Mac menu bar app: usage service, monitor, popover, menu bar icon |
| `Sources/CodaWidgetShared` | WidgetKit timeline provider and widget views (Mac + iPhone) |
| `Sources/CodaIOS` | iPhone companion app (reads the synced snapshot) |
| `Scripts/coda-statusline.sh` | Claude Code status line hook |
| `project.yml` | XcodeGen spec for all four targets |

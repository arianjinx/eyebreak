# EyeBreak

macOS menu bar 20-20-20 eye breaks with blink and posture reminders. One native Swift binary.

After 20 minutes of focus, EyeBreak covers every screen for a 20-second break, so you look about 20 feet away. Every third break is a 5-minute long break. The menu bar title counts down to the next break.

## Quick start

```sh
bun run start -- -focusSeconds 5 -breakSeconds 5
```

The eye icon appears in the menu bar. After 5 seconds a break covers every screen for 5 seconds. Click Skip, or press Esc twice, to end it early.

## Requirements

- macOS 14 or later, on Apple silicon (the release build is arm64).
- Xcode or the Swift 6.2 toolchain or later.
- Bun, which runs the scripts in `package.json`.

## Usage

The menu shows the countdown, Start break now, Postpone +1m, +5m and +15m, Pause or Resume, the focus time so far, and the next break's kind and length. Settings… changes the durations and the reminders.

The timer pauses while the screen is locked or the Mac sleeps. The packaged app adds itself to Login Items on its first run, and Start at Login in the menu turns that off.

EyeBreak is not on any store and nothing is deployed: you build it on your own Mac. To install the app in /Applications and open it:

```sh
bun run install:app
```

## Configuration

Settings live in the app's defaults. A launch argument overrides one for that run, as in the quick start.

| Setting | Default | What it means |
|---|---|---|
| `focusSeconds` | 1200 | Focus time before each break |
| `breakSeconds` | 20 | Length of a short break |
| `longBreakSeconds` | 300 | Length of a long break |
| `sessionsPerLongBreak` | 3 | Every Nth break is a long one |
| `blinkEnabled`, `postureEnabled` | YES | Show the blink or posture reminder between breaks |

## Development

```sh
bun run test      # swift test in apps/app
bun run check     # the gate: tests, release build, secret and privacy checks
bun run bundle    # builds dist/EyeBreak.app
scripts/score     # the goal's rungs, see GOAL.md
```

The gate needs [gitleaks](https://github.com/gitleaks/gitleaks) and [osv-scanner](https://github.com/google/osv-scanner), which checks `bun.lock` against known advisories at api.osv.dev; `bash .agents/setup` installs both. `bun install` turns on the pre-push hook that runs it.

[Feature gaps](docs/notes/research-2026-12-11-feature-gaps.md) lists the features added on 11 December 2026 and the ones left out, with why.

`apps/app/Sources/EyeBreakCore` holds the timer as a pure state machine with its tests. `apps/app/Sources/EyeBreak` is the AppKit shell: the menu, the overlay, the reminder cards and Settings.

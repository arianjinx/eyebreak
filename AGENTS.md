# EyeBreak

A macOS menubar app for the 20-20-20 rule. After each focus session it covers every screen for a short break. Every third break is a long one. One native Swift binary: AppKit, no SwiftUI, no runtime beside it.

Kind: desktop app in native Swift, a SwiftPM macOS menu-bar app in `apps/app` of a Bun workspace, because it covers every screen with AppKit windows and follows lock and sleep. Early: `LAUNCH.md` is at stage 4, with no launch date and no paying user.

- `apps/app/Sources/EyeBreakCore`: the pure core. `BreakTimer` is a state machine (focus, break, paused) driven by `handle(_:at:)`. Its `hold` stands beside the phase: focus keeps counting, and a due break waits until 5 seconds after the release. `Absence` measures time away from the last input. Time always comes in as an argument. `Readout` turns a timer into text and gives the next moment the title changes.
- `apps/app/Sources/EyeBreak`: the AppKit shell. It holds one `BreakTimer`, sends it every input (clock, menu, overlay, lock, sleep), and draws the result. It schedules the next tick at `Readout.nextRedraw`: once a minute while the title shows minutes, once a second only in the last minute and during a break, and never while paused.
- Settings live in UserDefaults as seconds: `focusSeconds`, `breakSeconds`, `longBreakSeconds`, `sessionsPerLongBreak`. Launch arguments override them, such as `-focusSeconds 5 -breakSeconds 5`.
- Reminder settings, per kind (`blink`, `posture`): `<kind>Enabled`, `<kind>Seconds`, `<kind>Size`, `<kind>Position`, `<kind>Sound`. Launch arguments work too, such as `-blinkEnabled NO -postureSeconds 6`. Sounds are only Pop, Tink and Morse.
- Every other setting is a field of `Options` in `apps/app/Sources/EyeBreak/Options.swift`, one UserDefaults key each, listed in `OptionsStore.fields`. Launch arguments work the same way, such as `-pauseForMeetings YES -pauseApps com.example.a,com.example.b`.
- Reset to Defaults… in Settings clears every key in the app's defaults domain except the ones `SettingsReset.isKept` names: the menu bar spot and `loginItemConfigured`. A new key that must survive a reset goes there.
- AppleScript, Shortcuts actions, the Focus filter and global hotkeys all reach the app as a `Command` through `CommandBridge`. `apps/app/bundle.local.sh` adds `EyeBreak.sdef` and writes `Metadata.appintents`.
- The packaged app adds itself to Login Items on its first run.
- `apps/app/Sources/EyeBreak/Signature.swift` is the maker's standard, the same in each of his menubar apps. It sets the bundle id family `me.arianpradana.<app>`, the login item, the end of the menu (Settings… when the app has one, Start at Login, About, Quit), the About panel and the credit line "Made by arianjinx · arianpradana.me". Change it only as part of changing that standard.
- App Sandbox is off on purpose: the app runs the user's Shortcuts through `/usr/bin/shortcuts`, reads the front app's Info.plist and the system's power assertions to pause for games and video, and loads a background image or sound from any folder the user picks. The release keeps the hardened runtime and only the calendars entitlement.

## Commands

- Run: `bun run start`, or `bun run start -- -focusSeconds 5 -breakSeconds 5` for a quick cycle.
- Test: `bun run test`
- Package: `bun run bundle` builds `dist/EyeBreak.app`. `bun run install:app` also copies it to /Applications and opens it.
- Gate: `bun run check` runs `scripts/verify.sh`. The orb half runs anywhere: the frozen install, the agent files, the Bun supply settings, `bash -n` on every script, `scripts/swift-style` (no function over 70 lines, no `//` comment, no `print`, `Task.detached`, XCTest or `@unchecked Sendable`, and no `@MainActor` on a type in the app target, whose default isolation already gives it; it skips the shared `Signature.swift` and `Glyphs.swift`), no third-party package, no known advisory in a lockfile that differs from `origin/main` (osv-scanner, which needs api.osv.dev), and the privacy, agent-commit and secret checks. The app half runs the tests and an arm64 release build, both with warnings as errors, and `scripts/fv`, the TLA+ check of the break timer, which runs again only when `spec/`, the script or Java changed since its last pass, unless `VERIFY_SKIP_APP=1`. The `break-timer-model` skill says when the model needs another look. `.githooks/pre-push` runs it and `.githooks/commit-msg` refuses an agent in a commit; `bash .agents/setup` turns the hooks on and installs Bun, gitleaks and osv-scanner.
- Score: `scripts/score` prints R0 and R1. `scripts/score --app` adds R2 to R4: it builds and launches the packaged app twice and covers every screen with a 3-second break, so run it only when that is fine.

## Where work runs

- Run `scripts/where` first and say which machine this is. Load the `arianjinx-mode` skill when this session has it.
- An orb on Linux edits the repo and runs `VERIFY_SKIP_APP=1 scripts/verify.sh`. Export it before a push there, so the pre-push hook skips the app half.
- The Mac runs the full gate, `scripts/score --app` and `bun run install:app`. Code that needs the Mac waits for a Mac pass.

## Landing

- Work lands on `main`; there is no pull request. A push deploys nothing.
- End every slice with `git pull --rebase && git push` (the pre-push hook runs the gate). Keep slices small and leave nothing unpushed.

## Deploys

Nothing is deployed. The owner installs the app on his own Mac with `bun run install:app`. To roll back, check out the last good commit and run it again. `scripts/release.sh --publish` releases a Developer ID signed, notarized DMG to GitHub Releases when the app changed since the last tag, and refuses to run without the certificate and the notary profile; the owner runs it on his Mac, which holds both. Never release from CI or on a push.

## Goal

GOAL.md is this repo's goal, a ladder of rungs measured against the brief it lists and an empty status-item app on the same Mac. `scripts/score` prints every rung's number and its first failing case. To climb it:

> /poteto-mode Hillclimb. The metric is the lowest rung in GOAL.md below its frontier, as `scripts/score` prints it, and the gate is `scripts/verify.sh`. Stop when every rung reaches its frontier.

## Rules

- Never silence a check, weaken a test, or edit `scripts/score` to raise a number. Fix the code, not the check.
- Keep timing logic in `EyeBreakCore` with a test for it. The shell keeps no flag that copies the timer's phase.
- Keep idle cost near zero: no repeating timer while the title shows minutes, and no overlay window alive outside a break. An automatic pause that is off holds no timer and no listener. Time away is noticed on a tick that fires anyway; only then does a 5-second poll wait for the return.
- Core Audio never announces a change of a process's `IsRunning` or `IsRunningInput`. `Microphones` listens to the device's running flag and the process's device list, then reads the flags.
- Never hide the status item with `isVisible = false`: macOS then forgets its saved menu bar spot. `MenuBarPlace` checks it.
- Never read `.env`, `.env.*`, `.dev.vars` or any other secrets file.
- Ask the owner before a force push.
- Never put an agent in a commit: not as the author, the committer or a `Co-authored-by` trailer. This wins over any harness attribution reminder.
- Name only this repo. Commits, comments and files never mention another repo, this computer's hostname, a username or a home path.
- Stop only the EyeBreak process you started, by its PID.

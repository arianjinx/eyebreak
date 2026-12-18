# Goal: an eye break app that keeps every rule of its brief and costs nothing while you work

EyeBreak climbs a ladder with pstack's poteto-mode Hillclimb. Each rung has a number measured by `scripts/score` against the brief below and an empty AppKit status-item app on the same Mac. A rung counts only when `scripts/verify.sh` passes on the same commit.

| Rung | Name | Law | Score | Baseline | Frontier |
|---|---|---|---|---|---|
| R0 | Gate | All three | `scripts/verify.sh` passes: tests, an arm64 release build, and no secret, home path or agent identity leaks | yes | yes |
| R1 | Brief | Never wrong | Rules of the brief that a passing test holds, higher is better. `scripts/score --all` lists the missing ones | 14/16 | 16/16 |
| R2 | On screen | Never wrong | `--app`: the packaged app covers every screen during a 3-second break and uncovers them after it, higher is better | 2/2 on 1 screen | 2/2 on every screen count |
| R3 | Idle CPU | Never slow | `--app`: CPU seconds in 30 seconds of idle focus time, lower is better | 0.00 | 0.00, as an empty status-item app |
| R4 | Idle memory | Never slow | `--app`: resident memory in MB after 35 seconds idle, lower is better | 71.5 | 60.7, an empty status-item app on the same Mac |
| R6 | Floor | Never slow | `--app`: physical footprint in MB after 35 seconds idle; it passes under 20 MB | 13.0 MB at f4f8f22 | under 20 MB, the floor every menu bar app holds |
| R5 | Taste | A person | The owner says yes to the overlay, the menu and Settings, from screenshots | not asked | yes |

Every rung serves one of three laws: the code is never wrong, never leaks, and is never slow. The gate holds the leak law: gitleaks over every commit, and no home path, hostname or agent in a commit. EyeBreak has no package dependencies, so it needs no dependency rung, and it keeps no user data beyond its own settings. Framework, language, architecture and infrastructure are free choices made for those laws. Change any of them when it moves a rung and no law breaks.

Climb in order: a rung above an unmet one does not count. Speed rungs start after every correctness rung reaches its frontier. R5 moves only on the owner's yes, so agents stop at R6.

Baseline measured at commit 72114d3 on 11 December 2026, on an arm64 Mac with one screen. R1 missed the two rules with no test: the menu's items (15) and the icon keeping its place (16). R3 and R4 print the empty app's numbers as `frontier` on every run, because they depend on the Mac.

## The brief

R1's rules, one test or more each:

1. The defaults are the 20-20-20 rule: 20 minutes of focus, then a 20-second break.
2. Every third break (N, a setting) is a long one of 5 minutes.
3. Focus turns into a break when it is due, and the break into fresh focus.
4. All durations and N are settings.
5. A Skip button ends the break.
6. Esc pressed twice ends the break.
7. Postpone +1m, +5m and +15m push the break back.
8. Start break now starts the upcoming break.
9. Pause and Resume.
10. The timer pauses while the screen is locked or the Mac sleeps.
11. The menu bar title counts down to the next break.
12. The title ticks every second only in the last minute and during a break, otherwise once a minute, and never while paused.
13. The overlay covers its screen above normal windows, on all Spaces and over full-screen apps.
14. Blink and posture reminders fit between breaks and never show during one.
15. The menu lists the countdown, Start break now, the three Postpones, Pause or Resume, the focus time so far, the next break's kind and length, Settings…, Start at Login, About and Quit.
16. The menu bar icon keeps its place after every login and restart.

## Measuring

- `scripts/score` measures R0 and R1. `scripts/score --app` adds R2 to R4 and R6 and covers every screen with a 3-second break, so run it only when that is fine.
- Keep a change only when its rung went up and no other rung went down.
- Never edit `scripts/score` to raise a number.

## Sources of truth

In order of trust:

1. The brief above, with the owner's later changes in the commit history: the name EyeBreak, the bundle id `me.arianpradana.eyebreak`, and the blink and posture reminders.
2. Apple's AppKit documentation for `NSStatusItem`, `NSWindow` levels and `SMAppService`.

Every intended difference from the brief goes in `docs/DEVIATIONS.md`, with the reason. Only the owner adds one.

## Out of scope

- A Stats tab. The brief rules it out.
- The App Store, TestFlight and notarization. The app ships as a bundle signed with the owner's own identity, for his own Macs.
- `Signature.swift`, unless the owner changes the standard it holds. The same file ships in each of the maker's menubar apps.

## Direction for the maker's menu bar apps

This app is one of the maker's menu bar apps, which share a signature, a brand and a Swift guideline. The owner set their direction on 17 December 2026:

- The next apps, in this order: a menu bar organizer, a window manager, a keep-awake app, and an audio device switcher that keeps the preferred microphone, speakers and alert-sound device selected when another device connects or takes over. Never name or hint at an app any of them was inspired by.
- Agents study a closed app with REA (morluto/rea) and may decompile it to learn how a feature works. They write every line themselves, copy no code or assets, and stop when the app's licence forbids looking inside it. An open-source app is read from its source instead.
- Every app, this one included, aims at two speed bars: it beats the app it replaces, side by side on the same Mac, and it starts in under 100 ms and idles under 20 MB with 0% CPU. A benchmark run stays quick.
- Every app ships free, signed and notarized, on GitHub Releases.

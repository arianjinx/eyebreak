---
name: break-timer-model
description: Model-check and property-test the EyeBreak break timer (BreakTimer phases, pause reasons, deadlines, cooldown, time away, skip and postpone rules) and the reminder plan. Use before and after any change to apps/app/Sources/EyeBreakCore/BreakTimer.swift or apps/app/Sources/EyeBreakCore/Nudges.swift, or when a pause, cooldown, skip, postpone or long-break bug is reported.
---

# Break timer model

`BreakTimer` decides when the screen is covered and when it is not. A wrong pause rule covers the screen in a meeting or never covers it again. Two checks guard it:

- `spec/BreakTimer.tla`: a TLA+ model of `BreakTimer.handle(_:at:)`, checked by TLC over every order of events in small bounds.
- `apps/app/Tests/EyeBreakCoreTests/TimerPropertyTests.swift`: runs the real `BreakTimer` through 1,500 seeded random walks of 200 events each, and checks the same rules after every event. It also checks 3,000 random reminder plans from `NudgePlan.plan`.

## Run

```sh
scripts/fv                                  # TLC: safety, liveness, known finding. A few minutes.
swift test --package-path apps/app --filter TimerProperties         # the property tests. About 1 s.
```

`scripts/fv` needs java 11 or newer and `tla2tools.jar` v1.7.4 at `$HOME/.cache/tlaplus/v1.7.4/tla2tools.jar`, or at the path in `TLA2TOOLS_JAR`. It prints `fv: green` or `fv: RED` with the shortest counterexample. Read every TLC result, passing or failing, with the pstack `/statechart` skill. It shows a violation as its shortest path in plain words, and draws the state chart of a passing model.

## What each check promises

| Property | Plain rule | Harm when broken |
| --- | --- | --- |
| `PausedIffReasons` | The timer is paused exactly when it holds a pause reason. | A pause with no reason never ends, so breaks stop for good. |
| `DeadlinesAreReasons` | Every key in `deadlines` is a current pause reason. | A stale deadline resumes or re-pauses at a random later time. |
| `CooldownOnlyAfterAuto` | `cooldown` holds only after the last automatic pause ended, while no automatic pause holds, and it has a deadline. | A break covers the screen while a meeting is still on, or the cooldown never ends. |
| `SessionsBelowLimit` | `sessionsDone < sessionsPerLongBreak`. | The long-break count drifts. |
| `NoBreakWhilePaused` | A running break has no pause reason and no deadline. | A break runs during a lock or a meeting. |
| `RemainingNonNegative` | Remaining time is never negative. | The menu bar shows a negative countdown. |
| `UserPauseEndsOnlyByUser` | A user pause ends only by `resume(.user)`, its own deadline on a tick, `startBreak` or `startLongBreak`. Never by unlock, wake or an automatic resume. | Unlocking the Mac silently undoes "Pause". |
| `PostponeWithinLimits` | A postpone is granted only outside a break and under both the session and the day limit in force. | Breaks can be postponed forever. |
| `SkipFollowsRule` | Skip ends a break only as `SkipRule` allows. | A firm break can be skipped. |
| `AwayCountsOnlyWhenLongEnough` | `returned(awaySeconds:)` counts as a break only when `awayCountsAsBreak` is on, no break runs, and the time away lasted the upcoming break. | A short trip away skips a long break. |
| `NoUnaskedBreakWhileHeld` | While held or in the grace period, only `startBreak` or `startLongBreak` starts a break. | A break covers the screen in the middle of dictation. |
| `ReleasedBreakStarts` (liveness, `spec/Live.cfg`) | Once nothing holds it and only time passes, a focusing timer reaches a break. | One microphone use stops breaks for good. |
| `TimedPauseEnds` (liveness, `spec/Live.cfg`) | Once only timed reasons (`pauseFor`, `cooldown`) hold the pause and only time passes, the timer runs again. | The timer stays paused forever. |

The property tests check all of these on the real code, plus: `focusElapsed` never falls inside one focus session (a session ends at a break, `restart`, or time away counted as a break). Every `sessionsPerLongBreak`-th break taken is long. A scheduled break starts only in focus. A `pauseFor` deadline is now plus its seconds. A pause held only by timed reasons ends on one tick at its last deadline. Reminder plans stay inside the session, with no two marks (the session start, each reminder, the break) closer than `NudgePlan.cardSeconds`. The walks also record that they reached each interesting case: cooldown, a user deadline, a skip refused and allowed, time away counted, a postpone refused by the day limit, and a pause held only by timed reasons.

## Fixed finding

The first run found that lowering `sessionsPerLongBreak` in Settings left `sessionsDone` at or above it: with 3, take two breaks, then set 2, and `sessionsDone` stayed 2. `apply(_:at:)` and `endSession` now cap the count at `sessionsPerLongBreak - 1`, and `SessionsBelowLimit` checks it with `SessionChoices = {1, 2}`. The test `loweringSessionsPerLongBreakKeepsTheCountBelowIt` holds it on the real code.

## Coverage record

Sync commit: the last commit that changed this file, `git log -1 --format=%h -- .agents/skills/break-timer-model/SKILL.md`. At that commit the model and the tests describe `BreakTimer.swift` and `Nudges.swift` as they are.

| Code | Model (`spec/BreakTimer.tla`) |
| --- | --- |
| `BreakTimer.handle(_:at:)`, every `Event` case | `Handle(s, e)`, one `CASE` arm per event |
| `beginBreak`, `endBreak`, `endSession`, `endSession(away:)` | `BeginBreak`, `EndBreak`, `EndSession`, `EndAway` |
| `hold`, `holdsBreaks(at:)` | the `hold` field; `Advance` ends the grace period |
| `upcomingBreak`, `countsAsBreak` | `Upcoming`, `CountsAsBreak` |
| `drop`, `pause(_:at:)`, `resume(_:at:)` | `Drop`, `PauseIn`, `Pause`, `Resume` |
| `tick(at:)` in `.paused` | `ResumeEach` |
| `canPostpone`, `countPostpone`, `day(of:)` | `CanPostpone`, `CountPostpone`, `Today`, `NewDay` |
| `skipAvailableAt`, `canSkip` | `CanSkip` |
| `apply(_:at:)` | `Apply` |
| time passing between events | `Advance` |
| `PauseReason.isAutomatic` | `Automatic` |
| `NudgePlan.plan`, `NudgeClock` | property tests only |

Run `git diff $(git log -1 --format=%h -- .agents/skills/break-timer-model/SKILL.md) -- apps/app/Sources/EyeBreakCore/BreakTimer.swift apps/app/Sources/EyeBreakCore/Nudges.swift`. Any change there means the model needs another look.

## Bounds and what is left out

- One TLA+ time unit is one second step. Focus is 1 or 2 units, a short break 1, a long break 2, a cooldown 0 or 1 (2 in `Live.cfg`), `pauseFor` 2, `postpone` 1, time away 1 or 2, the grace period after a hold 1. `sessionsPerLongBreak` is 1 or 2. Postpone limits are nil or 1. A step that would push remaining focus past 3 or a postpone count past 2 is not explored.
- The rules (`skip`, `awayCountsAsBreak`, `cooldownSeconds`, both postpone limits) are picked at start and stay fixed. `updateSettings` changes only `focusSeconds` and `sessionsPerLongBreak`. The property tests change everything, but `sessionsPerLongBreak` only goes up there because of the known finding.
- Reasons are reduced by symmetry: `asleep`, `away` and `offHours` take exactly the branches of `locked`. The seven automatic reasons take the branches of `meeting` and `video`. `pause(.cooldown)` is never sent, because the app never sends it.
- Ticks come on time in the model: remaining focus stops at 0. Late ticks, fractional seconds, day changes from the real calendar, and `warningSeconds` are covered only by the property tests. `waitsForTyping` and `Absence` have unit tests only.
- The AppKit shell in `apps/app/Sources/EyeBreak` is not covered: what it sends, and when it schedules ticks.
- The liveness check assumes ticks and time keep coming (weak fairness on `Tick` and `Advance`), and that nothing else happens once the pause holds only timed reasons (`quiet`).

## When a check fails

1. Read the TLC trace with `/statechart`, or the property test's failure message. It prints the seed, the step, the broken rule and the last 60 events with their times.
2. Replay the steps against `BreakTimer.swift` by hand, or in a small Swift Testing test. If the real code does what the trace says, it is a bug in the code: report it with the steps and do not weaken the property.
3. If the real code does something else, the model or the test expectation is wrong. Fix it to match the code and the rule, and say why in the commit.
4. For an intended behavior change, change the code, the matching `Handle` arm, the property test expectation and this file in one commit. Then rerun both checks, and move the sync commit only after the model matches the code at that commit.

## Proving a check can still fail

Copy `spec/` to a scratch directory, break one arm there, and run `FV_SPEC_DIR=<copy> scripts/fv`. For example, remove `!.dl[r] = NoDl` from `Drop`, and `DeadlinesAreReasons` fails on `pauseFor` then `resume(.user)`. For the Swift side, break `BreakTimer.swift` in a copy of the package and run `swift test --package-path apps/app --filter TimerProperties` there. Never break the real `apps/app/Sources/`.

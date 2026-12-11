# Feature gaps

Features EyeBreak lacked on 11 December 2026. Items 1 to 27 are built, each off by default unless it says otherwise, with tests in `RulesTests`, `TimerPropertyTests` and `ShellTests`. Items 28 to 30 stay out, for the reasons given under them.

## Pausing on its own

1. Pause during calls and online meetings, found from a microphone in use, with a list of microphones that count.
2. Pause while a video plays, with a list of apps to leave out.
3. Pause while the screen is recorded or shared.
4. Pause while a game runs.
5. Pause while one of a chosen list of apps is in front.
6. Pause during a calendar event, from the calendars you pick.
7. Pause while a chosen macOS Focus is on, through a Focus filter.
8. A short cooldown after an automatic pause ends, and an alert, with a sound, when one starts.
9. Pause for a set time, such as 30 minutes or an hour, not only until Resume.
10. Working hours: start and stop the timer on a weekly schedule.

## Breaks

11. Count time away from the Mac as a break, and start a fresh focus session after it.
12. A warning before a break starts, with its own short countdown.
13. Breaks at set times of day, beside the ones the timer sets.
14. Firmer breaks: a limit on postpones per session and per day, breaks that cannot be skipped, Skip only after a short wait, and no Quit during a break.
15. A setting for what Esc pressed twice does.
16. A button on the break screen that locks the Mac.
17. Run a Shortcut when a break starts or ends.
18. Your own break screen: a background image, and your own messages for short and long breaks.
19. Sounds when a break starts and ends, from a short list or your own file.
20. Notifications when a break starts and ends, and a nudge when you keep working past a break.

## Reminders

21. Dim the screen a little while a blink or posture reminder shows.
22. Keep reminders out of screen recordings and shared screens.
23. Show reminders only on the screen in use.
24. Keep showing reminders while the timer is paused.

## Control

25. Global keyboard shortcuts to start a break, pause, postpone and skip.
26. AppleScript commands and Shortcuts actions: start, stop, pause, pause for a set time, resume, postpone, start the next break, start a long break, open Settings.
27. A popover with a large countdown and the break buttons, in place of the plain menu.

## Outside the brief

28. Stats: screen time, breaks taken, skips and postpones. Left out: the brief rules out a Stats tab.
29. iPhone and iPad apps, with breaks synced across devices. Left out: a separate product, with an account or iCloud sync and the App Store, which GOAL.md puts out of scope.
30. Automatic updates. Left out: the app ships ad-hoc signed to the owner's own Macs, so there is no signed feed to update from. `bun run install:app` is the update.

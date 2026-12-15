<p><img src="docs/icon.png" width="96" height="96" alt="EyeBreak icon"></p>

# EyeBreak

macOS menu bar 20-20-20 eye breaks with blink and posture reminders. One native Swift binary.

<!-- Screenshot slot: save docs/screenshot.png, the EyeBreak countdown and its menu in the menu bar, then put ![The EyeBreak countdown and its menu in the menu bar](docs/screenshot.png) here. -->

EyeBreak follows the 20-20-20 rule. After 20 minutes of focus, it covers every screen for a 20-second break, so you look at something about 20 feet away. Every third break is a 5-minute long break. The menu bar shows the time left until the next break, and small cards remind you to blink and to sit up straight in between.

The timer pauses while the screen is locked or the Mac sleeps. It can also pause on its own during calls, videos, screen sharing, games, the apps you pick, calendar events or a Focus. You can start, pause and postpone breaks from the menu, from global shortcuts, from Shortcuts or from AppleScript.

## Install

1. Download `EyeBreak-<version>.dmg` from the [latest release](https://github.com/arianjinx/eyebreak/releases/latest).
2. Open the DMG and drag EyeBreak onto the Applications folder.
3. Open EyeBreak from Applications. The eye icon and the countdown appear in the menu bar.

EyeBreak needs macOS 14 or later on a Mac with Apple silicon. On its first run it adds itself to Login Items, so it starts each time you log in. Turn that off with Start at Login in its menu.

> [!NOTE]
> If macOS says it could not verify that EyeBreak is free of malware, open System Settings › Privacy & Security, scroll down and select Open Anyway next to EyeBreak. Then open EyeBreak again. macOS asks this only once, and only for a build that Apple has not notarized.

## Use

The menu shows the countdown, Start break now, Postpone by 1, 5 or 15 minutes, Pause or Resume, your focus time so far, and the next break's kind and length. During a break, click Skip or press Esc twice to end it early.

Settings… changes the durations, the reminders and when EyeBreak pauses on its own. The main defaults are:

| Setting | Default |
| --- | --- |
| Focus time before each break | 20 minutes |
| Short break | 20 seconds |
| Long break | 5 minutes |
| Long break after | every 3 breaks |
| Blink and posture reminders | On |

## Permissions

EyeBreak asks for each permission only when you turn on the setting that needs it.

| Permission | When it asks | Why |
| --- | --- | --- |
| Notifications | When you turn on a notification setting | To tell you when a break starts or ends. |
| Calendars | When you turn on pausing during calendar events | To read the times of events in the calendars you pick. It reads nothing else and keeps nothing. |

EyeBreak makes no network connections.

## Uninstall

1. Open the EyeBreak menu and turn off Start at Login.
2. Choose Quit from the same menu.
3. Drag EyeBreak from Applications to the Trash.
4. To remove its settings too, run:

   ```sh
   defaults delete me.arianpradana.eyebreak
   ```

## Build from source

You need a Mac with Apple silicon, Xcode with Swift 6.2 or later, and [Bun](https://bun.sh).

```sh
bash .agents/setup
bun run install:app
```

`bun run install:app` builds `dist/EyeBreak.app`, copies it to Applications and opens it. To try short breaks from source, run `bun run start -- -focusSeconds 5 -breakSeconds 5`. `scripts/release.sh` builds the DMG for a release.

[AGENTS.md](AGENTS.md) lists every command and how the code is laid out, and [GOAL.md](GOAL.md) holds the goals the project measures itself against. [The feature notes](docs/notes/research-2026-12-11-feature-gaps.md) list what EyeBreak does and what it leaves out, and why.

## License

[MIT](LICENSE), © 2026 Arian Pradana.

Made by [arianjinx](https://arianpradana.me).

<p><img src="docs/icon.png" width="96" height="96" alt="EyeBreak icon"></p>

# EyeBreak

macOS menu bar app that reminds you to rest your eyes every 20 minutes. One native Swift binary.

![EyeBreak's menu bar countdown, its countdown panel and its break screen](docs/screenshot.png)

EyeBreak follows the 20-20-20 rule. After 20 minutes of focus, it covers every screen for a 20-second break, so you look at something about 20 feet away. Every third break is a 5-minute long break. The menu bar shows the time left until the next break, and small cards remind you to blink and to sit up straight in between.

A due break waits while an app is using the microphone, such as during dictation or a call, and starts once the microphone has been off for 5 seconds. It also waits up to a minute while you type. If one app never lets go of the microphone, the menu names it and offers to stop waiting for it.

The timer pauses while the screen is locked, the Mac sleeps, or nobody has touched it for 3 minutes. Time away counts as rest, and 5 minutes or more counts as the long break. The timer can also pause on its own during calls, videos, screen sharing, games, the apps you pick, calendar events or a Focus.

## Install

1. Download `EyeBreak-<version>.dmg` from the [latest release](https://github.com/arianjinx/eyebreak/releases/latest).
2. Open the DMG and drag EyeBreak onto the Applications folder.
3. Open EyeBreak from Applications. Its icon and the countdown appear in the menu bar.

EyeBreak needs macOS 14 or later on a Mac with Apple silicon. Each release is signed and notarized by Apple, so it opens with no warning. On its first run it adds itself to System Settings › General › Login Items & Extensions (Login Items on macOS 14), so it starts each time you log in. Turn that off with Start at Login in its menu.

## Use

The menu shows the countdown, Start break now, Postpone by 1, 5 or 15 minutes, Pause or Resume, your focus time so far, and the next break's kind and length. During a break, click Skip or press Esc twice to end it early. You can also start, pause and postpone breaks from global shortcuts, from Shortcuts or from AppleScript.

Settings… changes the durations, the reminders and when EyeBreak pauses on its own. The main defaults are:

| Setting | Default |
| --- | --- |
| Focus time before each break | 20 minutes |
| Short break | 20 seconds |
| Long break | 5 minutes |
| Long break after | every 3 breaks |
| Blink and posture reminders | On |
| Hold a due break while the microphone is in use or you type | On |

## Permissions

EyeBreak asks for each permission only when you turn on the setting that needs it.

| Permission | When it asks | Why |
| --- | --- | --- |
| Notifications | When you turn on a notification setting | To tell you when a break starts or ends. |
| Calendars | When you turn on pausing during calendar events | To read the times of events in the calendars you pick. It reads nothing else and keeps nothing. |

EyeBreak sees which app uses the microphone without opening it, so it needs no microphone permission. It makes no network connections.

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

`bun run install:app` builds `dist/EyeBreak.app`, copies it to Applications and opens it. It needs a Developer ID or Apple Development certificate. Without one, run `scripts/bundle.sh` and open the app in `dist/`. To try short breaks from source, run `bun run start -- -focusSeconds 5 -breakSeconds 5`. `scripts/release.sh` builds the DMG for a release. [AGENTS.md](AGENTS.md) lists every command and how the code is laid out, and [GOAL.md](GOAL.md) holds the goals the project measures itself against.

## Contributing

This is a personal project. Open an issue before you send a pull request.

## License

[MIT](LICENSE), © 2026 Arian Pradana.

Made by [arianjinx](https://arianpradana.me).

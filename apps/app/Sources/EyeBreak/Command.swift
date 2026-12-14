import EyeBreakCore

/// What AppleScript, Shortcuts, Focus filters and global hotkeys ask the app to do.
enum Command: Equatable, Sendable {
  case event(Event)
  /// Ends any user pause and starts a fresh focus session.
  case start
  /// A user pause until Resume.
  case stop
  case togglePause
  case openSettings

  /// The most minutes a script or Shortcut can pause or postpone for: one day.
  /// Any other process can send these, and `minutes * 60` past `Int.max / 60` would crash the app.
  nonisolated static let maxMinutes = 24 * 60

  /// A pause for `minutes`, or until Resume when it is 0 or less.
  nonisolated static func pause(minutes: Int) -> Command {
    minutes > 0 ? .event(.pauseFor(seconds: min(minutes, maxMinutes) * 60)) : .event(.pause(.user))
  }

  /// A postpone of at least 1 minute.
  nonisolated static func postpone(minutes: Int) -> Command {
    .event(.postpone(seconds: min(max(1, minutes), maxMinutes) * 60))
  }
}

/// The one door into the app for code that runs outside its menus. The app sets `run` at launch.
@MainActor
enum CommandBridge {
  static var run: ((Command) -> Void)?
}

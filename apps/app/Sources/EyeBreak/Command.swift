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
}

/// The one door into the app for code that runs outside its menus. The app sets `run` at launch.
@MainActor
enum CommandBridge {
  static var run: ((Command) -> Void)?
}

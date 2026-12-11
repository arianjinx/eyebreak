import AppIntents
import EyeBreakCore

/// Shortcuts actions. Each one sends a command to the running app.
struct StartBreakIntent: AppIntent {
  static let title: LocalizedStringResource = "Start Break Now"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.event(.startBreak)); return .result() }
}

struct StartLongBreakIntent: AppIntent {
  static let title: LocalizedStringResource = "Start Long Break"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.event(.startLongBreak)); return .result() }
}

struct SkipBreakIntent: AppIntent {
  static let title: LocalizedStringResource = "Skip Break"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.event(.skipBreak)); return .result() }
}

struct StartTimerIntent: AppIntent {
  static let title: LocalizedStringResource = "Start EyeBreak"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.start); return .result() }
}

struct StopTimerIntent: AppIntent {
  static let title: LocalizedStringResource = "Stop EyeBreak"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.stop); return .result() }
}

struct PauseIntent: AppIntent {
  static let title: LocalizedStringResource = "Pause EyeBreak"
  @Parameter(title: "Minutes", description: "0 pauses until Resume.", default: 0) var minutes: Int
  @MainActor func perform() async throws -> some IntentResult {
    CommandBridge.run?(minutes > 0 ? .event(.pauseFor(seconds: minutes * 60)) : .event(.pause(.user)))
    return .result()
  }
}

struct ResumeIntent: AppIntent {
  static let title: LocalizedStringResource = "Resume EyeBreak"
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.event(.resume(.user))); return .result() }
}

struct PostponeIntent: AppIntent {
  static let title: LocalizedStringResource = "Postpone Break"
  @Parameter(title: "Minutes", default: 5) var minutes: Int
  @MainActor func perform() async throws -> some IntentResult {
    CommandBridge.run?(.event(.postpone(seconds: max(1, minutes) * 60)))
    return .result()
  }
}

struct OpenSettingsIntent: AppIntent {
  static let title: LocalizedStringResource = "Open EyeBreak Settings"
  static let openAppWhenRun = true
  @MainActor func perform() async throws -> some IntentResult { CommandBridge.run?(.openSettings); return .result() }
}

/// A Focus filter: while a Focus that sets it is on, the timer pauses. When the Focus ends,
/// macOS runs it again with the default, off, and the pause ends.
struct PauseBreaksFocusFilter: SetFocusFilterIntent {
  static let title: LocalizedStringResource = "Pause Breaks"
  static var description: IntentDescription? { "Pause EyeBreak while this Focus is on." }
  @Parameter(title: "Pause breaks", default: false) var pauseBreaks: Bool
  var displayRepresentation: DisplayRepresentation { pauseBreaks ? "Breaks paused" : "Breaks run" }

  @MainActor func perform() async throws -> some IntentResult {
    CommandBridge.run?(.event(pauseBreaks ? .pause(.focusMode) : .resume(.focusMode)))
    return .result()
  }
}

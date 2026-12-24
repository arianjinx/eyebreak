import AppKit
import EyeBreakCore
@preconcurrency import UserNotifications

/// A change in the timer that the app answers with a sound, a notification or a Shortcut.
enum Transition: Equatable {
  case breakStarted(BreakKind)
  case breakEnded
  case autoPaused(PauseReason)

  static func between(_ before: BreakTimer, _ after: BreakTimer) -> [Transition] {
    var changes: [Transition] = []
    switch (before.phase, after.phase) {
    case (.onBreak, .onBreak): break
    case (_, .onBreak(let kind, _, _)): changes.append(.breakStarted(kind))
    case (.onBreak, _): changes.append(.breakEnded)
    default: break
    }
    let added = after.pauseReasons.subtracting(before.pauseReasons).filter(\.isAutomatic)
    changes += PauseReason.allCases.filter(added.contains).map(Transition.autoPaused)
    return changes
  }
}

/// What the app does outside its own windows when a break starts or ends.
enum Effects {
  static func run(_ transition: Transition, options: Options) {
    switch transition {
    case .breakStarted(let kind):
      play(options.breakStartSound, path: options.breakStartSoundPath)
      shortcut(options.breakStartShortcut)
      if options.notifyBreakStart { notify("\(Readout.name(kind)) Break", "Look at something 20 feet away.") }
    case .breakEnded:
      play(options.breakEndSound, path: options.breakEndSoundPath)
      shortcut(options.breakEndShortcut)
      if options.notifyBreakEnd { notify("Break Over", "Back to focus.") }
    case .autoPaused(let reason):
      guard options.alertOnAutoPause else { return }
      NSSound(named: "Tink")?.play()
      notify("Timer Paused", "Paused for \(reason.title).")
    }
  }

  static func play(_ sound: BreakSound, path: String) {
    switch sound {
    case .none: return
    case .file: NSSound(contentsOfFile: path, byReference: true)?.play()
    case .pop, .tink, .morse: NSSound(named: sound.rawValue.capitalized)?.play()
    }
  }

  static func shortcut(_ name: String) {
    guard !name.isEmpty else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    process.arguments = ["run", "--", name]
    try? process.run()
  }

  /// Asks for permission when a notification setting is turned on, not at the first break.
  static func askToNotify() {
    guard Signature.isPackaged else { return }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
  }

  static func notify(_ title: String, _ body: String) {
    guard Signature.isPackaged else { return }
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { settings in
      guard settings.authorizationStatus == .authorized else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
  }

  private static let lockNow: (@convention(c) () -> Void)? = {
    guard let symbol = dlsym(dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_LAZY), "SACLockScreenImmediate") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) () -> Void).self)
  }()

  static func lockScreen() {
    if let lockNow { return lockNow() }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["displaysleepnow"]
    try? process.run()
  }

  /// Seconds since the last key press.
  static func keyIdleSeconds() -> TimeInterval {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
  }

  /// Seconds since the last key press, click or mouse move.
  static func idleSeconds() -> TimeInterval {
    CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
  }
}

extension PauseReason {
  var title: String {
    switch self {
    case .user: "you"
    case .locked: "a locked screen"
    case .asleep: "sleep"
    case .away: "time away"
    case .meeting: "a call or meeting"
    case .video: "a video"
    case .screenShare: "a shared screen"
    case .game: "a game"
    case .app: "an app in front"
    case .calendar: "a calendar event"
    case .focusMode: "a Focus"
    case .offHours: "time outside working hours"
    case .cooldown: "a short cooldown"
    }
  }
}

import AppKit
import EyeBreakCore

/// Covers every screen while the timer is on a break, and holds no window otherwise.
final class OverlayController: NSObject {
  private unowned let host: TimerHost
  private var windows: [OverlayWindow] = []
  private var escapes = DoubleTap()
  /// Set when the person ends the break, so the overlay goes at once instead of fading.
  private var dismissedByPerson = false
  /// Set when the person keeps working on a break; the hint asks them to rest.
  private var stillWorking = false
  static let stillWorkingHint = "Still working? Rest your eyes until the break ends."

  init(host: TimerHost) {
    self.host = host
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  /// Shows, updates or removes the overlay to match the timer's phase.
  func sync(timer: BreakTimer, at now: Date = .now) {
    guard case .onBreak(let kind, _, let ends) = timer.phase else { return tearDown() }
    if windows.isEmpty { build() }
    var face = Self.face(timer, options: host.options, escapePending: escapes.isWaiting(at: now), kind: kind, ends: ends, at: now)
    if stillWorking { face.message = Self.stillWorkingHint }
    for window in windows { window.show(face) }
  }

  /// Asks the person on the break screen to stop working, in place of a notification the overlay would hide.
  func nudge() {
    stillWorking = true
    sync(timer: host.timer)
  }

  /// A strong ease-out: quick to appear, gentle to settle.
  static let easeOut = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)

  private static func fade(_ windows: [NSWindow], to alpha: CGFloat, duration: TimeInterval, then done: @escaping @MainActor () -> Void = {}) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = easeOut
      for window in windows { window.animator().alphaValue = alpha }
    } completionHandler: {
      MainActor.assumeIsolated { done() }
    }
  }

  static func face(_ timer: BreakTimer, options: Options, escapePending: Bool, kind: BreakKind, ends: Date, at now: Date) -> OverlayWindow.Face {
    OverlayWindow.Face(
      kind: kind, remaining: ends.timeIntervalSince(now), escapePending: escapePending,
      escapeHint: options.escapeAction == .lock ? "Press Esc again to lock the screen" : "Press Esc again to skip",
      message: kind == .long ? options.longBreakMessage : options.shortBreakMessage,
      skipIn: timer.skipAvailableAt.map { max(0, $0.timeIntervalSince(now)) },
      showsLock: options.lockButton, imagePath: options.breakImagePath)
  }

  private func build() {
    escapes = DoubleTap()
    windows = NSScreen.screens.map { screen in
      let window = OverlayWindow(screen: screen)
      window.onEscape = { [weak self] in self?.escape() }
      window.onSkip = { [weak self] in
        self?.dismissedByPerson = true
        self?.host.send(.skipBreak)
      }
      window.onLock = { [weak self] in
        self?.dismissedByPerson = true
        Effects.lockScreen()
      }
      window.alphaValue = 0
      return window
    }
    dismissedByPerson = false
    stillWorking = false
    NSApp.activate()
    for window in windows { window.orderFrontRegardless() }
    (windows.first { $0.screen == NSScreen.main } ?? windows.first)?.makeKey()
    Self.fade(windows, to: 1, duration: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.15 : 0.25)
    if case .onBreak(let kind, _, _) = host.timer.phase {
      NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
        .announcement: "\(Readout.name(kind)) break", .priority: NSAccessibilityPriorityLevel.high.rawValue,
      ])
    }
  }

  /// A break that ends on its own fades out; one the person ended goes at once.
  private func tearDown() {
    let leaving = windows
    windows = []
    guard !leaving.isEmpty else { return }
    guard !dismissedByPerson else { return leaving.forEach { $0.orderOut(nil) } }
    Self.fade(leaving, to: 0, duration: 0.2) { leaving.forEach { $0.orderOut(nil) } }
  }

  private func escape() {
    let now = Date.now
    let action = host.options.escapeAction
    if action != .nothing, escapes.press(at: now) {
      dismissedByPerson = true
      if action == .lock { Effects.lockScreen() } else { host.send(.skipBreak) }
    } else {
      sync(timer: host.timer, at: now)
    }
  }

  @objc private func screensChanged() {
    guard !windows.isEmpty else { return }
    dismissedByPerson = true
    tearDown()
    sync(timer: host.timer)
  }
}

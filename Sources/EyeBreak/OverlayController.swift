import AppKit
import EyeBreakCore

/// Covers every screen while the timer is on a break, and holds no window otherwise.
final class OverlayController: NSObject {
  private unowned let host: TimerHost
  private var windows: [OverlayWindow] = []
  private var escapes = DoubleTap()

  init(host: TimerHost) {
    self.host = host
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
  }

  /// Shows, updates or removes the overlay to match the timer's phase.
  func sync(timer: BreakTimer, at now: Date = .now) {
    guard case .onBreak(let kind, let ends) = timer.phase else { return tearDown() }
    if windows.isEmpty { build() }
    let face = Self.face(timer, options: host.options, escapePending: escapes.isWaiting(at: now), kind: kind, ends: ends, at: now)
    for window in windows { window.show(face) }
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
      window.onSkip = { [weak self] in self?.host.send(.skipBreak) }
      window.onLock = { Effects.lockScreen() }
      return window
    }
    NSApp.activate()
    for window in windows { window.orderFrontRegardless() }
    (windows.first { $0.screen == NSScreen.main } ?? windows.first)?.makeKey()
  }

  private func tearDown() {
    for window in windows { window.orderOut(nil) }
    windows = []
  }

  private func escape() {
    let now = Date.now
    let action = host.options.escapeAction
    if action != .nothing, escapes.press(at: now) {
      if action == .lock { Effects.lockScreen() } else { host.send(.skipBreak) }
    } else {
      sync(timer: host.timer, at: now)
    }
  }

  @objc private func screensChanged() {
    guard !windows.isEmpty else { return }
    tearDown()
    sync(timer: host.timer)
  }
}

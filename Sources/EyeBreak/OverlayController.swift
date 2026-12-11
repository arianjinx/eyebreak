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
    let remaining = ends.timeIntervalSince(now)
    let pending = escapes.isWaiting(at: now)
    for window in windows { window.show(kind: kind, remaining: remaining, escapePending: pending) }
  }

  private func build() {
    escapes = DoubleTap()
    windows = NSScreen.screens.map { screen in
      let window = OverlayWindow(screen: screen)
      window.onEscape = { [weak self] in self?.escape() }
      window.onSkip = { [weak self] in self?.host.send(.skipBreak) }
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
    if escapes.press(at: now) {
      host.send(.skipBreak)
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

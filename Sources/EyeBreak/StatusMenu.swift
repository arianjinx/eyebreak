import AppKit
import EyeBreakCore

/// The menubar item and its menu. Everything shown comes from the timer it is handed.
final class StatusMenu: NSObject, NSMenuDelegate {
  private unowned let host: TimerHost
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let menu = NSMenu()
  private let countdown = NSMenuItem()
  private let startNow = NSMenuItem()
  private let postpones = [60, 300, 900].map { seconds in
    let entry = NSMenuItem(title: "Postpone +\(seconds / 60)m", action: #selector(postpone(_:)), keyEquivalent: "")
    entry.tag = seconds
    return entry
  }
  private let pause = NSMenuItem()
  private let focusTime = NSMenuItem()
  private let upcoming = NSMenuItem()
  private var refresh: Timer?

  init(host: TimerHost) {
    self.host = host
    super.init()
    configureButton()
    configureMenu()
  }

  func update(timer: BreakTimer, at now: Date = .now) {
    item.button?.title = " " + Readout.title(timer, at: now)
  }

  func menuWillOpen(_ menu: NSMenu) {
    refreshItems()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refreshItems() }
    }
    RunLoop.main.add(timer, forMode: .common)
    refresh = timer
  }

  func menuDidClose(_ menu: NSMenu) {
    refresh?.invalidate()
    refresh = nil
  }

  private func configureButton() {
    guard let button = item.button else { return }
    let image = NSImage(systemSymbolName: "eye", accessibilityDescription: "EyeBreak")
    image?.isTemplate = true
    button.image = image
    button.imagePosition = .imageLeading
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    item.menu = menu
  }

  private func configureMenu() {
    menu.delegate = self
    menu.autoenablesItems = false
    countdown.isEnabled = false
    focusTime.isEnabled = false
    upcoming.isEnabled = false
    startNow.title = "Start break now"
    startNow.action = #selector(startBreak)
    pause.action = #selector(togglePause)
    let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
    let quit = NSMenuItem(title: "Quit EyeBreak", action: #selector(quit), keyEquivalent: "q")
    let entries: [NSMenuItem] =
      [countdown, startNow] + postpones + [pause, .separator(), focusTime, upcoming, .separator(), settings, quit]
    for entry in entries {
      if entry.action != nil { entry.target = self }
      menu.addItem(entry)
    }
  }

  private func refreshItems(at now: Date = .now) {
    let timer = host.timer
    let clock = Readout.clock(timer.remaining(at: now))
    var onBreak = false
    var userPaused = false
    switch timer.phase {
    case .focus: countdown.title = "Break starts in \(clock)"
    case .onBreak: countdown.title = "Break ends in \(clock)"; onBreak = true
    case .paused(_, _, let reasons): countdown.title = "Paused · \(clock) left"; userPaused = reasons.contains(.user)
    }
    startNow.isEnabled = !onBreak
    for entry in postpones { entry.isEnabled = !onBreak }
    pause.title = userPaused ? "Resume" : "Pause"
    pause.isEnabled = !onBreak
    focusTime.title = "Current focus time: \(Readout.length(seconds: Int(timer.focusElapsed(at: now))))"
    let kind = timer.upcomingBreak
    upcoming.title = "Upcoming break: \(Readout.name(kind)) · \(Readout.length(seconds: timer.settings.seconds(of: kind)))"
    update(timer: timer, at: now)
  }

  @objc private func startBreak() { host.send(.startBreak) }
  @objc private func postpone(_ sender: NSMenuItem) { host.send(.postpone(seconds: sender.tag)) }
  @objc private func togglePause() {
    if case .paused(_, _, let reasons) = host.timer.phase, reasons.contains(.user) {
      host.send(.resume(.user))
    } else {
      host.send(.pause(.user))
    }
  }
  @objc private func openSettings() { host.openSettings() }
  @objc private func quit() { NSApp.terminate(nil) }
}

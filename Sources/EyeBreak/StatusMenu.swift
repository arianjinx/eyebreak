import AppKit
import EyeBreakCore

/// The menubar item and its menu. Everything shown comes from the timer it is handed.
final class StatusMenu: NSObject, NSMenuDelegate {
  private unowned let host: TimerHost
  let item = Signature.shared.statusItem(length: NSStatusItem.variableLength)
  let menu = NSMenu()
  private let countdown = NSMenuItem()
  private let startNow = NSMenuItem()
  private let postpones = [60, 300, 900].map { seconds in
    let entry = NSMenuItem(title: "Postpone +\(seconds / 60)m", action: #selector(postpone(_:)), keyEquivalent: "")
    entry.tag = seconds
    return entry
  }
  private let pause = NSMenuItem()
  private let pauseFor = NSMenuItem(title: "Pause for", action: nil, keyEquivalent: "")
  private lazy var popover = CountdownPopover(host: host)
  private var popoverOn = false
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
    if popoverOn { popover.refresh(at: now) }
  }

  /// With the popover on, a click shows the large countdown and its buttons; a right-click still shows the menu.
  func usePopover(_ on: Bool) {
    popoverOn = on
    item.menu = on ? nil : menu
    item.button?.target = on ? self : nil
    item.button?.action = on ? #selector(clicked) : nil
    item.button?.sendAction(on: on ? [.leftMouseUp, .rightMouseUp] : [.leftMouseUp])
  }

  @objc private func clicked() {
    guard let button = item.button else { return }
    if NSApp.currentEvent?.type == .rightMouseUp {
      popover.close()
      item.menu = menu
      button.performClick(nil)
      item.menu = nil
    } else {
      popover.toggle(from: button)
    }
  }

  func menuWillOpen(_ menu: NSMenu) {
    Signature.shared.refresh()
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
    let durations = NSMenu()
    for minutes in [30, 60, 120] {
      let entry = NSMenuItem(title: minutes < 60 ? "\(minutes) minutes" : minutes == 60 ? "1 hour" : "\(minutes / 60) hours", action: #selector(pauseForMinutes(_:)), keyEquivalent: "")
      entry.tag = minutes
      entry.target = self
      durations.addItem(entry)
    }
    pauseFor.submenu = durations
    let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
    settings.target = self
    let entries: [NSMenuItem] = [countdown, startNow] + postpones + [pause, pauseFor, .separator(), focusTime, upcoming]
    for entry in entries {
      if entry.action != nil { entry.target = self }
      menu.addItem(entry)
    }
    Signature.shared.menuFooter(settings: settings).forEach(menu.addItem)
  }

  private func refreshItems(at now: Date = .now) {
    let timer = host.timer
    let clock = Readout.clock(timer.remaining(at: now))
    var onBreak = false
    var userPaused = false
    switch timer.phase {
    case .focus: countdown.title = "Break starts in \(clock)"
    case .onBreak: countdown.title = "Break ends in \(clock)"; onBreak = true
    case .paused(_, _, let reasons): countdown.title = Self.pausedLine(reasons, clock: clock, deadline: timer.nextDeadline, at: now); userPaused = reasons.contains(.user)
    }
    startNow.isEnabled = !onBreak
    for entry in postpones { entry.isEnabled = timer.canPostpone(at: now) }
    pause.title = userPaused ? "Resume" : "Pause"
    pause.isEnabled = !onBreak
    pauseFor.isEnabled = !onBreak
    focusTime.title = "Current focus time: \(Readout.length(seconds: Int(timer.focusElapsed(at: now))))"
    let kind = timer.upcomingBreak
    upcoming.title = "Upcoming break: \(Readout.name(kind)) · \(Readout.length(seconds: timer.settings.seconds(of: kind)))"
    update(timer: timer, at: now)
  }

  /// "Paused · 12:00 left", with why when the app paused on its own, and how long a timed pause still runs.
  static func pausedLine(_ reasons: Set<PauseReason>, clock: String, deadline: Date?, at now: Date) -> String {
    var line = "Paused · \(clock) left"
    if let reason = PauseReason.allCases.first(where: { reasons.contains($0) && $0 != .user }) { line += " · for \(reason.title)" }
    if let deadline { line += " · resumes in \(Readout.clock(deadline.timeIntervalSince(now)))" }
    return line
  }

  @objc private func pauseForMinutes(_ sender: NSMenuItem) { host.send(.pauseFor(seconds: sender.tag * 60)) }
  @objc private func startBreak() { host.send(.startBreak) }
  @objc private func postpone(_ sender: NSMenuItem) { host.send(.postpone(seconds: sender.tag)) }
  @objc private func togglePause() { host.run(.togglePause) }
  @objc private func openSettings() { host.openSettings() }
}

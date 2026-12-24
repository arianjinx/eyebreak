import AppKit
import EyeBreakCore

/// The menubar item and its menu. Everything shown comes from the timer it is handed.
/// The menu fills on its first open, so launch pays for the icon only.
final class StatusMenu: NSObject, NSMenuDelegate {
  private unowned let host: TimerHost
  let item = Signature.shared.statusItem(length: NSStatusItem.variableLength)
  let menu = NSMenu()
  private let countdown = NSMenuItem()
  private let startNow = NSMenuItem()
  private let stopWaiting = NSMenuItem()
  private let postpones = [60, 300, 900].map { seconds in
    let entry = NSMenuItem(title: StatusMenu.minutes(seconds / 60), action: #selector(postpone(_:)), keyEquivalent: "")
    entry.tag = seconds
    return entry
  }
  private let postpone = NSMenuItem(title: "Postpone", action: nil, keyEquivalent: "")
  private let pause = NSMenuItem()
  private let pauseFor = NSMenuItem(title: "Pause for", action: nil, keyEquivalent: "")
  private var pauseDurations: [NSMenuItem] = []
  private lazy var popover = CountdownPopover(host: host)
  private var popoverOn = false
  private let detail = NSMenuItem()
  private var refresh: Timer?

  init(host: TimerHost) {
    self.host = host
    super.init()
    configureButton()
    menu.delegate = self
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu.items.isEmpty else { return }
    configureMenu()
  }

  /// A paused timer shows the paused horizon with no text; otherwise the horizon and the time left.
  func update(timer: BreakTimer, at now: Date = .now) {
    guard let button = item.button else { return }
    var paused = false
    if case .paused = timer.phase { paused = true }
    button.image = (paused ? Glyph.horizonPaused : Glyph.horizon).menuBarImage(label: "EyeBreak")
    button.title = paused ? "" : " " + Readout.title(timer, at: now)
    button.setAccessibilityValue(Self.spoken(timer, at: now))
    if popoverOn { popover.refresh(at: now) }
  }

  /// What VoiceOver reads for the menu bar item: "Break in 20 minutes", not "20m".
  static func spoken(_ timer: BreakTimer, at now: Date) -> String {
    let left = Readout.length(seconds: Int(timer.remaining(at: now).rounded(.up)))
      .replacingOccurrences(of: "secs", with: "seconds").replacingOccurrences(of: "sec", with: "second")
      .replacingOccurrences(of: "mins", with: "minutes").replacingOccurrences(of: "min", with: "minute")
    switch timer.phase {
    case .focus where timer.isWaiting(at: now): return "Break due"
    case .focus: return "Break in \(left)"
    case .onBreak: return "On a break, \(left) left"
    case .paused: return "Paused"
    }
  }

  static func minutes(_ count: Int) -> String {
    count < 60 ? (count == 1 ? "1 Minute" : "\(count) Minutes") : count == 60 ? "1 Hour" : "\(count / 60) Hours"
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
    button.imagePosition = .imageLeading
    button.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    item.menu = menu
  }

  private func configureMenu() {
    menu.autoenablesItems = false
    countdown.isEnabled = false
    detail.isEnabled = false
    startNow.title = "Start Break Now"
    startNow.action = #selector(startBreak)
    stopWaiting.action = #selector(ignoreMicrophone)
    pause.action = #selector(togglePause)
    let durations = NSMenu()
    for minutes in [30, 60, 120] {
      let entry = NSMenuItem(title: Self.minutes(minutes), action: #selector(pauseForMinutes(_:)), keyEquivalent: "")
      entry.tag = minutes
      entry.target = self
      durations.addItem(entry)
    }
    durations.autoenablesItems = false
    pauseDurations = durations.items
    pauseFor.submenu = durations
    let later = NSMenu()
    later.autoenablesItems = false
    for entry in postpones {
      entry.target = self
      later.addItem(entry)
    }
    postpone.submenu = later
    let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
    settings.target = self
    let entries: [NSMenuItem] = [countdown, detail, .separator(), startNow, stopWaiting, postpone, pause, pauseFor]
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
    case .focus where timer.isWaiting(at: now): countdown.title = Self.waitingLine(timer, talkingTo: host.talkingTo)
    case .focus: countdown.title = "Break starts in \(clock)"
    case .onBreak: countdown.title = "Break ends in \(clock)"; onBreak = true
    case .paused(_, _, let reasons): countdown.title = Self.pausedLine(reasons, clock: clock, deadline: timer.nextDeadline, at: now); userPaused = reasons.contains(.user)
    }
    startNow.isEnabled = !onBreak
    stopWaiting.isHidden = !timer.isWaiting(at: now) || host.talkingTo.isEmpty
    stopWaiting.title = "Never Wait for \(Self.names(host.talkingTo))"
    for entry in postpones { entry.isEnabled = timer.canPostpone(at: now) }
    pause.title = userPaused ? "Resume" : "Pause"
    pause.isEnabled = !onBreak
    for entry in pauseDurations { entry.isEnabled = !onBreak }
    detail.title = Self.detailLine(timer, at: now)
    update(timer: timer, at: now)
  }

  /// Why a due break has not started, naming each app on the microphone so one that never lets go is easy to spot.
  static func waitingLine(_ timer: BreakTimer, talkingTo apps: [MicrophoneApp]) -> String {
    if !apps.isEmpty { return "Break due · \(names(apps)) \(apps.count == 1 ? "is" : "are") using the microphone" }
    return timer.hold == .held ? "Break due · waiting while you type" : "Break due · starting in a moment"
  }

  private static func names(_ apps: [MicrophoneApp]) -> String { apps.map(\.name).formatted(.list(type: .and)) }

  /// The second state line: the next break's kind and length, and the focus time so far outside a break.
  static func detailLine(_ timer: BreakTimer, at now: Date) -> String {
    let kind = timer.upcomingBreak
    let line = "\(Readout.name(kind)) break · \(Readout.length(seconds: timer.settings.seconds(of: kind)))"
    if case .onBreak = timer.phase { return line }
    return line + " · focused \(Readout.length(seconds: Int(timer.focusElapsed(at: now))))"
  }

  /// "Paused · 12:00 left", with why when the app paused on its own, and how long a timed pause still runs.
  static func pausedLine(_ reasons: Set<PauseReason>, clock: String, deadline: Date?, at now: Date) -> String {
    var line = "Paused · \(clock) left"
    if let reason = PauseReason.allCases.first(where: { reasons.contains($0) && $0 != .user }) { line += " · for \(reason.title)" }
    if let deadline { line += " · resumes in \(Readout.clock(deadline.timeIntervalSince(now)))" }
    return line
  }

  @objc private func pauseForMinutes(_ sender: NSMenuItem) { host.send(.pauseFor(seconds: sender.tag * 60)) }
  @objc private func ignoreMicrophone() {
    var options = host.options
    options.waitIgnoredApps += host.talkingTo.map(\.id)
    host.update(options)
  }

  @objc private func startBreak() { host.send(.startBreak) }
  @objc private func postpone(_ sender: NSMenuItem) { host.send(.postpone(seconds: sender.tag)) }
  @objc private func togglePause() { host.run(.togglePause) }
  @objc private func openSettings() { host.openSettings() }
}

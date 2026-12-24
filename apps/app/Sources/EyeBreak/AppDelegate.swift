import AppKit
import EyeBreakCore
@preconcurrency import UserNotifications

/// What the menu, overlay and settings window need from the app: read the timer, send it events.
protocol TimerHost: AnyObject {
  var timer: BreakTimer { get }
  var options: Options { get }
  /// The apps on the microphone that a due break waits for.
  var talkingTo: [MicrophoneApp] { get }
  func send(_ event: Event)
  func run(_ command: Command)
  func openSettings()
  /// Saves new options and applies them at once.
  func update(_ options: Options)
}

/// Owns the one `BreakTimer`, feeds it every input, and redraws from its phase after each event.
final class AppDelegate: NSObject, NSApplicationDelegate, TimerHost, UNUserNotificationCenterDelegate {
  private(set) var options: Options
  private(set) var timer: BreakTimer
  private var clock: Timer?
  private lazy var statusMenu = StatusMenu(host: self)
  private lazy var overlay = OverlayController(host: self)
  private lazy var autoPauses = AutoPauses(
    report: { [weak self] reason, on in self?.send(on ? .pause(reason) : .resume(reason)) },
    microphoneChanged: { [weak self] in
      self?.engagedUntil = .now
      self?.updateHold()
    })
  var talkingTo: [MicrophoneApp] { autoPauses.talkingTo }
  private lazy var hotKeys = HotKeys()
  private var nudgeClock = NudgeClock()
  private let cards = ReminderCards()
  private var reminderConfigs = ReminderStore.loadAll()
  private var settingsWindow: SettingsWindowController?
  private var absence = Absence()
  private var returnPoll: Timer?
  /// The last moment a call or a video explained a still keyboard and mouse. Rest starts after it.
  private var engagedUntil = Date.distantPast
  private var workedOnBreak = false

  override init() {
    let options = OptionsStore.load()
    self.options = options
    timer = BreakTimer(settings: options.applied(to: SettingsStore.load()), now: .now)
    super.init()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    Signature.shared.enableLoginOnFirstRun()
    if Signature.isPackaged { UNUserNotificationCenter.current().delegate = self }
    CommandBridge.run = { [weak self] in self?.run($0) }
    observeLockAndSleep()
    applyOptions()
    statusMenu.update(timer: timer)
    reschedule()
  }

  /// Banners still show while EyeBreak is the front app, as it is during a break.
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification
  ) async -> UNNotificationPresentationOptions { [.banner, .sound] }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if case .onBreak = timer.phase, options.blockQuitDuringBreak { return .terminateCancel }
    return .terminateNow
  }

  func send(_ event: Event) {
    let now = Date.now
    let before = timer
    timer.handle(event, at: now)
    for transition in Transition.between(before, timer) { Effects.run(transition, options: options) }
    if case .onBreak = before.phase {} else { workedOnBreak = false }
    statusMenu.update(timer: timer)
    overlay.sync(timer: timer)
    if case .onBreak = timer.phase, options.nudgeWhenWorkingOnBreak, !workedOnBreak, event == .tick, Effects.idleSeconds() < 1 {
      workedOnBreak = true
      overlay.nudge()
    }
    let reminders = ReminderStore.reminders(reminderConfigs)
    let due = nudgeClock.due(timer, reminders: reminders, whilePaused: options.remindersWhilePaused, at: now)
    if case .onBreak = timer.phase { cards.dismissAll() }
    for kind in due where talkingTo.isEmpty { cards.show(kind, config: reminderConfigs[kind] ?? kind.defaults, options: options) }
    reschedule()
  }

  func run(_ command: Command) {
    switch command {
    case .event(let event): send(event)
    case .start:
      send(.resume(.user))
      send(.restart)
    case .stop: send(.pause(.user))
    case .togglePause: send(timer.pauseReasons.contains(.user) ? .resume(.user) : .pause(.user))
    case .openSettings: openSettings()
    }
  }

  func update(_ options: Options) {
    let wantsNotifications = { (o: Options) in o.notifyBreakStart || o.notifyBreakEnd || o.alertOnAutoPause }
    if wantsNotifications(options), !wantsNotifications(self.options) { Effects.askToNotify() }
    OptionsStore.save(options)
    self.options = options
    applyOptions()
    send(.updateSettings(options.applied(to: timer.settings)))
  }

  private func applyOptions() {
    autoPauses.apply(options)
    hotKeys.apply(options.globalShortcuts)
    statusMenu.usePopover(options.popover)
    let working = options.workHours?.isWorking(at: .now, calendar: .current) ?? true
    send(working ? .resume(.offHours) : .pause(.offHours))
  }

  func openSettings() {
    let controller = settingsWindow ?? SettingsWindowController(
      settings: timer.settings, reminders: reminderConfigs, host: self,
      apply: { [weak self] settings in
        SettingsStore.save(settings)
        guard let self else { return }
        self.send(.updateSettings(self.options.applied(to: settings)))
      },
      applyReminder: { [weak self] kind, config in
        ReminderStore.save(config, for: kind)
        self?.reminderConfigs[kind] = config
        self?.reschedule()
      },
      preview: { [weak self] kind, config in
        guard let self else { return }
        self.cards.show(kind, config: config, options: self.options)
      },
      reset: { [weak self] in self?.resetSettings() })
    settingsWindow = controller
    controller.show()
  }

  /// Clears every saved setting, applies the defaults at once, and reopens Settings showing them.
  private func resetSettings() {
    SettingsReset.clear()
    options = OptionsStore.load()
    reminderConfigs = ReminderStore.loadAll()
    cards.dismissAll()
    applyOptions()
    send(.updateSettings(options.applied(to: SettingsStore.load())))
    settingsWindow?.close()
    settingsWindow = nil
    openSettings()
  }

    /// One timer, aimed at the earliest moment anything changes: the readout, a reminder, the end of a
  /// timed pause or cooldown, a break time of day, or the edge of working hours. A paused timer with
  /// none of those has no timer at all.
  private func reschedule() {
    clock?.invalidate()
    clock = nil
    let now = Date.now
    let reminders = ReminderStore.reminders(reminderConfigs)
    let breakTime = DailyTimes.next(after: now, minutes: options.breakTimes, calendar: .current)
    let candidates: [Date?] = [
      Readout.nextRedraw(timer, after: now),
      nudgeClock.next(timer, reminders: reminders, whilePaused: options.remindersWhilePaused, at: now),
      timer.nextDeadline,
      timer.isWaiting(at: now) && timer.hold == .held && talkingTo.isEmpty ? now.addingTimeInterval(1) : nil,
      breakTime,
      options.workHours?.nextChange(after: now, calendar: .current),
    ]
    guard let next = candidates.compactMap({ $0 }).min() else { return }
    let isBreakTime = next == breakTime
    let fire = Timer(fire: next.addingTimeInterval(0.02), interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.fired(breakTime: isBreakTime) }
    }
    fire.tolerance = 0.05
    RunLoop.main.add(fire, forMode: .common)
    clock = fire
  }

  private func fired(breakTime: Bool) {
    if let hours = options.workHours {
      let working = hours.isWorking(at: .now, calendar: .current)
      if working == timer.pauseReasons.contains(.offHours) { send(working ? .resume(.offHours) : .pause(.offHours)) }
    }
    if noticeAbsence() { return }
    updateHold(breakTime: breakTime)
    send(breakTime ? .scheduledBreak : .tick)
  }

  /// Holds a due break while the person talks or types, and lets it go when they stop.
  private func updateHold(breakTime: Bool = false) {
    let typing = options.waitForTyping && timer.waitsForTyping(keyIdle: Effects.keyIdleSeconds(), breakTime: breakTime, at: .now)
    let busy = typing || !talkingTo.isEmpty
    if busy != (timer.hold == .held) { send(busy ? .hold : .release) }
  }

  /// Pauses the timer when nobody has touched the Mac for a while and no call or video explains it.
  /// It looks only when the timer fires anyway, then checks every few seconds for the return.
  private func noticeAbsence() -> Bool {
    let idle = restSeconds()
    guard options.awayCountsAsBreak, case .focus = timer.phase, idle >= Absence.threshold else { return false }
    guard !AutoPauses.videoPlaying(ignoring: options.videoIgnoredApps) else {
      engagedUntil = .now
      return false
    }
    absence.leave(idle: idle, at: .now)
    let poll = Timer(timeInterval: 5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkReturn() } }
    poll.tolerance = 1
    RunLoop.main.add(poll, forMode: .common)
    returnPoll = poll
    send(.pause(.away))
    return true
  }

  /// How long the person has done nothing at the Mac, not even talk to it or watch it.
  private func restSeconds() -> TimeInterval {
    talkingTo.isEmpty ? min(Effects.idleSeconds(), Date.now.timeIntervalSince(engagedUntil)) : 0
  }

  private func checkReturn() {
    if Effects.idleSeconds() < 7, timer.pauseReasons.isDisjoint(with: [.locked, .asleep]) { comeBack() }
  }

  private func observeLockAndSleep() {
    let distributed = DistributedNotificationCenter.default()
    distributed.addObserver(self, selector: #selector(locked), name: .init("com.apple.screenIsLocked"), object: nil)
    distributed.addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    workspace.addObserver(self, selector: #selector(screensSlept), name: NSWorkspace.screensDidSleepNotification, object: nil)
    workspace.addObserver(self, selector: #selector(screensWoke), name: NSWorkspace.screensDidWakeNotification, object: nil)
  }

  private func leave() {
    absence.leave(idle: restSeconds(), at: .now)
    returnPoll?.invalidate()
    returnPoll = nil
  }

  /// Ends the absence once the person can use the Mac again: a wake behind the lock screen is not a return.
  private func comeBack() {
    guard timer.pauseReasons.isDisjoint(with: [.locked, .asleep]) else { return }
    returnPoll?.invalidate()
    returnPoll = nil
    if let away = absence.comeBack(at: .now) { send(.returned(awaySeconds: away)) }
    send(.resume(.away))
  }

  @objc private func locked() { leave(); send(.pause(.locked)) }
  @objc private func unlocked() { send(.resume(.locked)); comeBack() }
  @objc private func willSleep() { leave(); send(.pause(.asleep)) }
  @objc private func didWake() { send(.resume(.asleep)); comeBack() }
  @objc private func screensSlept() { leave() }
  @objc private func screensWoke() { comeBack() }
}

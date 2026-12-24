import AppKit
import Testing
import EyeBreakCore
@testable import EyeBreak

let shellStart = Date(timeIntervalSinceReferenceDate: 0)
func shellAt(_ seconds: TimeInterval) -> Date { shellStart.addingTimeInterval(seconds) }

final class FakeHost: TimerHost {
  var timer: BreakTimer
  var options = Options()
  var talkingTo: [MicrophoneApp] = []
  var commands: [Command] = []
  var updates: [Options] = []

  init(timer: BreakTimer = BreakTimer(now: .now)) { self.timer = timer }
  func send(_ event: Event) { commands.append(.event(event)); timer.handle(event, at: .now) }
  func run(_ command: Command) { commands.append(command) }
  func openSettings() { commands.append(.openSettings) }
  func update(_ options: Options) { updates.append(options); self.options = options }
}

func suite() -> UserDefaults {
  let name = "eyebreak-test-\(UUID().uuidString)"
  let defaults = UserDefaults(suiteName: name)!
  defaults.removePersistentDomain(forName: name)
  return defaults
}

@MainActor
@Suite struct MenuItems {
  init() { _ = NSApplication.shared }

  @Test func theMenuListsEveryItemOfTheBriefInOrder() {
    let host = FakeHost()
    let status = StatusMenu(host: host)
    status.menuNeedsUpdate(status.menu)
    status.menuWillOpen(status.menu)
    defer { status.menuDidClose(status.menu) }
    let titles = status.menu.items.filter { !$0.isSeparatorItem && !($0.isHidden && $0.title.hasPrefix("Never Wait")) }.map(\.title)
    let expected = [
      "Break starts in", "Short break · 20 secs · focused", "Start Break Now", "Postpone", "Pause", "Pause for", "Settings…", "Start at Login", "About", "Quit",
    ]
    #expect(titles.count == expected.count)
    for (title, prefix) in zip(titles, expected) { #expect(title.hasPrefix(prefix), "\(title) should start with \(prefix)") }
  }

  @Test func pausingTurnsPauseIntoResumeAndAPostponeLimitDisablesPostpone() throws {
    var rules = Rules.standard
    rules.postponesPerSession = 1
    let host = FakeHost(timer: BreakTimer(settings: Settings(focusSeconds: 1200, shortBreakSeconds: 20, longBreakSeconds: 300, sessionsPerLongBreak: 3, rules: rules), now: .now))
    let status = StatusMenu(host: host)
    host.send(.postpone(seconds: 60))
    host.send(.pause(.user))
    status.menuNeedsUpdate(status.menu)
    status.menuWillOpen(status.menu)
    defer { status.menuDidClose(status.menu) }
    #expect(status.menu.items.contains { $0.title == "Resume" })
    let later = try #require(status.menu.items.first { $0.title == "Postpone" }?.submenu)
    #expect(later.items.map(\.title) == ["1 Minute", "5 Minutes", "15 Minutes"])
    #expect(later.items.allSatisfy { !$0.isEnabled })
  }

  @Test func aTimedPauseSaysWhenItEnds() {
    let line = StatusMenu.pausedLine([.user], clock: "12:00", deadline: shellAt(1800), at: shellStart)
    #expect(line == "Paused · 12:00 left · resumes in 30:00")
    #expect(StatusMenu.pausedLine([.meeting], clock: "05:00", deadline: nil, at: shellStart) == "Paused · 05:00 left · for a call or meeting")
  }

  @Test func aHeldBreakNamesTheAppAndCanStopWaitingForIt() throws {
    let host = FakeHost(timer: BreakTimer(now: .now.addingTimeInterval(-1300)))
    host.send(.hold)
    host.talkingTo = [MicrophoneApp(id: "com.example.talk", name: "Talk")]
    let status = StatusMenu(host: host)
    status.menuNeedsUpdate(status.menu)
    status.menuWillOpen(status.menu)
    defer { status.menuDidClose(status.menu) }
    #expect(status.item.button?.title == " Due")
    #expect(status.menu.items.first?.title == "Break due · Talk is using the microphone")
    let ignore = try #require(status.menu.items.firstIndex { $0.title == "Never Wait for Talk" })
    #expect(!status.menu.items[ignore].isHidden)
    status.menu.performActionForItem(at: ignore)
    #expect(host.updates.last?.waitIgnoredApps == ["com.example.talk"])
  }

  @Test func theSecondStateLineDropsTheFocusTimeOnABreak() {
    var timer = BreakTimer(now: shellStart)
    #expect(StatusMenu.detailLine(timer, at: shellAt(180)) == "Short break · 20 secs · focused 3 mins")
    timer.handle(.startLongBreak, at: shellAt(180))
    #expect(StatusMenu.detailLine(timer, at: shellAt(181)) == "Long break · 5 mins")
  }
}

@MainActor
@Suite struct MenuBarPlace {
  init() { _ = NSApplication.shared }

  @Test func theItemIsSavedUnderTheAppID() {
    let status = StatusMenu(host: FakeHost())
    #expect(status.item.autosaveName == Signature.appID)
    let bundle = try? String(contentsOf: sourceRoot.appendingPathComponent("../../scripts/bundle.sh"), encoding: .utf8)
    #expect(bundle?.contains("<string>me.arianpradana.eyebreak</string>") == true)
  }

  @Test func thePopoverKeepsTheItemVisible() {
    let status = StatusMenu(host: FakeHost())
    status.usePopover(true)
    #expect(status.item.isVisible)
    #expect(status.item.menu == nil)
    status.usePopover(false)
    #expect(status.item.menu === status.menu)
  }

  @Test func noCodeHidesTheStatusItem() throws {
    let sources = sourceRoot.appendingPathComponent("Sources/EyeBreak")
    for file in try FileManager.default.contentsOfDirectory(atPath: sources.path) where file.hasSuffix(".swift") {
      let text = try String(contentsOf: sources.appendingPathComponent(file), encoding: .utf8)
      #expect(!text.contains("isVisible = false"), "\(file) hides a window or item; hiding the status item loses its saved spot")
    }
  }
}

let sourceRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@MainActor
@Suite struct OptionsStorage {
  @Test func resetRestoresEveryDefaultAndKeepsTheMenuBarSpotAndLoginFlag() throws {
    let name = "eyebreak-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    var options = Options()
    options.pauseForMeetings = true
    options.warningSeconds = 15
    OptionsStore.save(options, to: defaults)
    SettingsStore.save(Settings(focusSeconds: 600, shortBreakSeconds: 30, longBreakSeconds: 600, sessionsPerLongBreak: 5), to: defaults)
    ReminderStore.save(ReminderConfig(enabled: false, everySeconds: 60, size: .large, position: .topLeft, sound: .tink), for: .blink, to: defaults)
    defaults.set(320.0, forKey: "NSStatusItem Preferred Position eyebreak")
    defaults.set(true, forKey: "loginItemConfigured")

    SettingsReset.clear(defaults, domain: name)

    #expect(OptionsStore.load(defaults) == Options())
    #expect(SettingsStore.load(defaults) == .standard)
    #expect(ReminderStore.load(.blink, from: defaults) == ReminderKind.blink.defaults)
    #expect(defaults.double(forKey: "NSStatusItem Preferred Position eyebreak") == 320)
    #expect(defaults.bool(forKey: "loginItemConfigured"))
  }

  @Test func aHugeSavedLengthStopsAtTheSettingsMaximumAndAShortOneStays() throws {
    let name = "eyebreak-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(Int.max, forKey: "focusSeconds")
    defaults.set(Int.max, forKey: "longBreakSeconds")
    defaults.set(Int.max, forKey: "sessionsPerLongBreak")
    defaults.set(5, forKey: "breakSeconds")

    let settings = SettingsStore.load(defaults)

    #expect(settings.focusSeconds == 10_800)
    #expect(settings.longBreakSeconds == 3_600)
    #expect(settings.sessionsPerLongBreak == 12)
    #expect(settings.shortBreakSeconds == 5)
  }

  @Test func everyFieldRoundTrips() {
    let defaults = suite()
    var options = Options()
    options.warningSeconds = 15
    options.skip = .after
    options.pauseApps = ["com.example.keynote", "com.example.zoom"]
    options.breakTimes = [12 * 60 + 30]
    options.escapeAction = .lock
    options.breakStartSound = .tink
    options.popover = true
    OptionsStore.save(options, to: defaults)
    #expect(OptionsStore.load(defaults) == options)
  }

  @Test func outOfRangeNumbersClampAndUnknownChoicesKeepTheDefault() {
    let defaults = suite()
    defaults.set(500, forKey: "warningSeconds")
    defaults.set("sideways", forKey: "escapeAction")
    defaults.set("com.a, com.b,,", forKey: "pauseApps")
    let options = OptionsStore.load(defaults)
    #expect(options.warningSeconds == 60)
    #expect(options.escapeAction == .skip)
    #expect(options.pauseApps == ["com.a", "com.b"])
  }

  @Test func everyKeyIsUnique() {
    let keys = OptionsStore.fields.map(\.key)
    #expect(Set(keys).count == keys.count)
  }

  @Test func optionsReachTheTimerRules() {
    var options = Options()
    options.skip = .after
    options.skipAfterSeconds = 7
    options.postponesPerDay = 3
    options.cooldownSeconds = 20
    let rules = options.applied(to: .standard).rules
    #expect(rules == Rules(skip: .after(seconds: 7), postponesPerSession: nil, postponesPerDay: 3, awayCountsAsBreak: true, cooldownSeconds: 20))
  }
}

@MainActor
@Suite struct SettingsTabs {
  init() { _ = NSApplication.shared }

  @Test func aCheckboxSavesItsOption() throws {
    let host = FakeHost()
    let pane = OptionsPane(rows: OptionTabs.pausing, host: host)
    let box = try #require(pane.control(titled: "While a video plays") as? NSButton)
    box.performClick(nil)
    #expect(host.updates.last?.pauseForVideo == true)
  }

  @Test func breakTimesParseAndBadOnesDrop() throws {
    let host = FakeHost()
    let pane = OptionsPane(rows: OptionTabs.general, host: host)
    let field = try #require(pane.control(titled: "Also break at") as? NSTextField)
    field.stringValue = "9:05, 15:00, 25:00, noon"
    pane.changed(field)
    #expect(host.updates.last?.breakTimes == [545, 900])
  }

  @Test func aDependentRowFollowsItsCheckboxAndDaysSaveFromThePicker() throws {
    let host = FakeHost()
    let pane = OptionsPane(rows: OptionTabs.pausing, host: host)
    let except = try #require(pane.control(titled: "Except") as? NSTokenField)
    #expect(!except.isEnabled)
    try #require(pane.control(titled: "During calls") as? NSButton).performClick(nil)
    #expect(except.isEnabled)
    let days = try #require(pane.control(titled: "Days") as? NSSegmentedControl)
    let sunday = (0..<7).first { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 == 1 }!
    days.setSelected(true, forSegment: sunday)
    pane.changed(days)
    #expect(host.updates.last?.workDays == [1, 2, 3, 4, 5, 6])
  }

  @Test func everyRowOfEveryTabHasAControl() {
    let host = FakeHost()
    for rows in [OptionTabs.general, OptionTabs.breaks, OptionTabs.reminders, OptionTabs.notifications, OptionTabs.pausing] {
      let pane = OptionsPane(rows: rows, host: host)
      for row in rows { #expect(pane.control(titled: row.title) != nil) }
    }
  }
}

@MainActor
@Suite struct Outside {
  @Test(arguments: [
    ("start break", 0, Command.event(.startBreak)), ("start long break", 0, .event(.startLongBreak)),
    ("pause", 30, .event(.pauseFor(seconds: 1800))), ("pause", 0, .event(.pause(.user))),
    ("resume", 0, .event(.resume(.user))), ("postpone", 15, .event(.postpone(seconds: 900))),
    ("pause", Int.max, .event(.pauseFor(seconds: 86400))), ("pause", -5, .event(.pause(.user))),
    ("postpone", Int.max, .event(.postpone(seconds: 86400))), ("postpone", Int.min, .event(.postpone(seconds: 60))),
    ("skip break", 0, .event(.skipBreak)), ("start", 0, .start), ("stop", 0, .stop), ("open settings", 0, .openSettings),
  ])
  func appleScriptCommandsMapToTheApp(name: String, minutes: Int, expected: Command) {
    #expect(EyeBreakScriptCommand.command(named: name, minutes: minutes) == expected)
  }

  @Test func theDictionaryNamesEveryCommand() throws {
    let sdef = try String(contentsOf: sourceRoot.appendingPathComponent("assets/EyeBreak.sdef"), encoding: .utf8)
    for name in ["start", "stop", "pause", "resume", "postpone", "start break", "start long break", "skip break", "open settings"] {
      #expect(sdef.contains("name=\"\(name)\""), "\(name) is missing from EyeBreak.sdef")
      #expect(EyeBreakScriptCommand.command(named: name, minutes: 1) != nil)
    }
  }

  @Test func breaksStartAndEndAndAutomaticPausesAreReported() {
    var timer = BreakTimer(now: shellStart)
    let focus = timer
    timer.handle(.startBreak, at: shellAt(1))
    #expect(Transition.between(focus, timer) == [.breakStarted(.short)])
    let onBreak = timer
    timer.handle(.pause(.meeting), at: shellAt(2))
    #expect(Transition.between(onBreak, timer) == [.breakEnded, .autoPaused(.meeting)])
    let paused = timer
    timer.handle(.pause(.user), at: shellAt(3))
    #expect(Transition.between(paused, timer) == [])
  }

  @Test func calendarSpansKnowWhenTheyChange() {
    let spans = CalendarBusy.spans(from: [(shellAt(300), shellAt(600)), (shellAt(100), shellAt(200)), (shellAt(50), shellAt(50))])
    #expect(!CalendarBusy.isBusy(spans, at: shellAt(99)))
    #expect(CalendarBusy.isBusy(spans, at: shellAt(100)))
    #expect(!CalendarBusy.isBusy(spans, at: shellAt(200)))
    #expect(CalendarBusy.nextChange(spans, after: shellAt(200)) == shellAt(300))
    #expect(CalendarBusy.nextChange(spans, after: shellAt(600)) == nil)
  }
}

@MainActor
@Suite struct BreakScreen {
  init() { _ = NSApplication.shared }

  @Test func theFaceCarriesTheMessageSkipWaitAndLock() {
    var options = Options()
    options.longBreakMessage = "Stand up."
    options.escapeAction = .lock
    var rules = Rules.standard
    rules.skip = .after(seconds: 10)
    var timer = BreakTimer(settings: Settings(focusSeconds: 60, shortBreakSeconds: 20, longBreakSeconds: 300, sessionsPerLongBreak: 3, rules: rules), now: shellStart)
    timer.handle(.startLongBreak, at: shellAt(5))
    let face = OverlayController.face(timer, options: options, escapePending: true, kind: .long, ends: shellAt(305), at: shellAt(8))
    #expect(face.message == "Stand up.")
    #expect(face.skipIn == 7)
    #expect(face.showsLock)
    #expect(face.escapeHint.contains("lock"))
  }

  @Test func skipWaitsAndANeverSkipHidesIt() throws {
    let window = OverlayWindow(screen: try #require(NSScreen.main))
    window.show(OverlayWindow.Face(kind: .short, remaining: 20, escapePending: false, skipIn: 3))
    let skip = try #require(allButtons(window.contentView).first { $0.title.hasPrefix("Skip") })
    #expect(!skip.isEnabled && skip.title == "Skip in 3s")
    window.show(OverlayWindow.Face(kind: .short, remaining: 20, escapePending: false, skipIn: nil))
    #expect(skip.isHidden)
  }

  @Test func remindersStayOutOfScreenRecordings() {
    let panel = ReminderPanel(kind: .blink, config: ReminderKind.blink.defaults, visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 600))
    #expect(panel.sharingType == .none)
  }

  private func allButtons(_ view: NSView?) -> [NSButton] {
    guard let view else { return [] }
    return ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap { allButtons($0) }
  }
}

import Foundation
import Testing
@testable import EyeBreakCore

/// A seeded SplitMix64 generator, so every run walks the same sequences.
struct SplitMix {
  var state: UInt64

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }

  mutating func below(_ n: Int) -> Int { Int(next() % UInt64(n)) }
  mutating func within(_ range: ClosedRange<Int>) -> Int { range.lowerBound + below(range.count) }
  mutating func chance(_ percent: Int) -> Bool { below(100) < percent }
  mutating func pick<T>(_ items: [T]) -> T { items[below(items.count)] }

  mutating func rules() -> Rules {
    let skip: SkipRule
    switch below(3) {
    case 0: skip = .anytime
    case 1: skip = .after(seconds: within(0...30))
    default: skip = .never
    }
    return Rules(
      skip: skip,
      postponesPerSession: chance(40) ? nil : within(0...3),
      postponesPerDay: chance(40) ? nil : within(0...4),
      awayCountsAsBreak: chance(70),
      cooldownSeconds: chance(50) ? 0 : within(1...60))
  }

  mutating func settings(sessionsAtLeast least: Int = 1) -> Settings {
    Settings(
      focusSeconds: within(1...200), shortBreakSeconds: within(1...30), longBreakSeconds: within(1...90),
      sessionsPerLongBreak: within(least...max(4, least)), warningSeconds: within(0...10), rules: rules())
  }

  mutating func gap() -> TimeInterval {
    let half: TimeInterval = chance(15) ? 0.5 : 0
    switch below(100) {
    case 0..<10: return 0
    case 10..<80: return TimeInterval(within(1...30)) + half
    case 80..<97: return TimeInterval(within(31...600)) + half
    default: return TimeInterval(within(20_000...90_000))
    }
  }

  mutating func event(_ timer: BreakTimer) -> Event {
    let shellReasons = PauseReason.allCases.filter { $0 != .cooldown }
    switch below(100) {
    case 0..<20: return .tick
    case 20..<24: return .hold
    case 24..<28: return .release
    case 28..<31: return .startBreak
    case 31..<33: return .startLongBreak
    case 33..<36: return .restart
    case 36..<39: return .scheduledBreak
    case 39..<46: return .skipBreak
    case 46..<55: return .postpone(seconds: pick([1, 60, 300]))
    case 55..<69: return .pause(pick(shellReasons))
    case 69..<73: return .pauseFor(seconds: within(1...120))
    case 73..<89: return .resume(pick(PauseReason.allCases))
    case 89..<96: return .returned(awaySeconds: TimeInterval(within(0...200)))
    default: return .updateSettings(settings(sessionsAtLeast: timer.settings.sessionsPerLongBreak))
    }
  }
}

/// One random walk through the real timer, with what each rule expects after every event.
struct Walk {
  let seed: UInt64
  var timer: BreakTimer
  var now: Date
  var trace: [(Date, Event)] = []
  var failure: String?
  var seen: Set<String> = []
  var automaticEnded = false
  var breaksSinceLong = 0
  var lastElapsed: TimeInterval = 0
  var breakBegan: Date?
  var held = false
  var releasedAt: Date?
  var grantsThisSession = 0
  var grantsByDay: [Date: Int] = [:]

  init(seed: UInt64, settings: Settings) {
    self.seed = seed
    timer = BreakTimer(settings: settings, now: start, calendar: utc)
    now = start
  }

  mutating func step(_ event: Event, after gap: TimeInterval) {
    now += gap
    let before = timer
    timer.handle(event, at: now)
    trace.append((now, event))
    check(before, event)
  }

  mutating func expect(_ holds: Bool, _ rule: String) {
    guard !holds, failure == nil else { return }
    let steps = trace.map { "  at +\($0.0.timeIntervalSince(start))s \($0.1)" }
    failure = "seed \(seed), step \(trace.count): \(rule)\nsettings \(timer.settings)\n"
      + steps.suffix(60).joined(separator: "\n")
  }

  func upcoming(_ timer: BreakTimer) -> BreakKind {
    if case .onBreak(let kind, _, _) = timer.phase { return kind }
    return breaksSinceLong + 1 >= timer.settings.sessionsPerLongBreak ? .long : .short
  }

  mutating func take(_ kind: BreakKind) {
    breaksSinceLong = kind == .long ? 0 : breaksSinceLong + 1
  }

  mutating func check(_ before: BreakTimer, _ event: Event) {
    let wasOnBreak = isOnBreak(before)
    let onBreak = isOnBreak(timer)
    checkPauseShape(onBreak: onBreak)
    checkCooldown(before)
    checkUserPause(before, event)
    checkHold(before, event, wasOnBreak: wasOnBreak, onBreak: onBreak)
    checkEvent(before, event, wasOnBreak: wasOnBreak, onBreak: onBreak)
    let returnedCounted = checkReturned(before, event, wasOnBreak: wasOnBreak)
    let restarted = event == .restart
    let leftBreak = wasOnBreak && !onBreak
    checkSessionCount(before, leftBreak: leftBreak && !restarted, returnedCounted: returnedCounted, onBreak: onBreak)
    checkPostpone(before, event, wasOnBreak: wasOnBreak)
    checkElapsed(newSession: leftBreak || restarted || returnedCounted, onBreak: onBreak)
    if !wasOnBreak, onBreak { breakBegan = now }
    expect(timer.remaining(at: now) >= 0, "remaining is never negative")
    expect(timer.remaining(at: now.addingTimeInterval(100_000)) >= 0, "remaining is never negative, even long after")
    checkTimedPauseEnds()
  }

  mutating func checkPauseShape(onBreak: Bool) {
    let reasons = timer.pauseReasons
    if case .paused(_, _, let held) = timer.phase { expect(!held.isEmpty, "a paused timer holds at least one reason") }
    expect(Set(timer.deadlines.keys).isSubset(of: reasons), "every deadline belongs to a current pause reason")
    if onBreak {
      expect(reasons.isEmpty && timer.deadlines.isEmpty, "no pause reason or deadline survives into a break")
    }
  }

  mutating func checkCooldown(_ before: BreakTimer) {
    let reasons = timer.pauseReasons
    let hadAutomatic = before.pauseReasons.contains(where: \.isAutomatic)
    let hasAutomatic = reasons.contains(where: \.isAutomatic)
    if reasons.isEmpty || hasAutomatic {
      automaticEnded = false
    } else if hadAutomatic {
      automaticEnded = true
    }
    if reasons.contains(.cooldown) {
      seen.insert("cooldown")
      expect(automaticEnded && !hasAutomatic, "a cooldown holds only after the last automatic pause ended")
      expect(timer.deadlines[.cooldown] != nil, "a cooldown always has a deadline")
    }
  }

  mutating func checkUserPause(_ before: BreakTimer, _ event: Event) {
    guard before.pauseReasons.contains(.user), !timer.pauseReasons.contains(.user) else { return }
    let byUser: Bool
    switch event {
    case .resume(.user), .startBreak, .startLongBreak: byUser = true
    case .tick: byUser = before.deadlines[.user].map { now >= $0 } ?? false
    default: byUser = false
    }
    if case .tick = event { seen.insert("user deadline") }
    expect(byUser, "a user pause ends only by the user or its own deadline, never by a lock, sleep or automatic resume")
  }

  func holdsBreaks() -> Bool { held || releasedAt.map { now < $0.addingTimeInterval(5) } ?? false }

  mutating func checkHold(_ before: BreakTimer, _ event: Event, wasOnBreak: Bool, onBreak: Bool) {
    switch event {
    case .hold:
      held = true
      releasedAt = nil
    case .release where held:
      held = false
      releasedAt = now
    case .tick, .scheduledBreak:
      if holdsBreaks() { expect(wasOnBreak || !onBreak, "no break starts on its own while held or within 5 s of the release") }
      if case .focus(let due, _, _) = before.phase, event == .tick, now >= due {
        seen.insert(holdsBreaks() ? "break waited" : "break started")
        expect(onBreak != holdsBreaks(), "a due break starts on a tick exactly when nothing holds it")
      }
    default: break
    }
  }

  mutating func checkEvent(_ before: BreakTimer, _ event: Event, wasOnBreak: Bool, onBreak: Bool) {
    switch event {
    case .pause(let reason):
      expect(timer.pauseReasons.contains(reason), "a pause holds its reason, and ends a running break")
    case .pauseFor(let seconds):
      expect(timer.pauseReasons.contains(.user), "a timed pause holds the user reason")
      expect(timer.deadlines[.user] == now.addingTimeInterval(TimeInterval(seconds)), "a timed pause ends at now plus its seconds")
    case .scheduledBreak:
      let focused: Bool
      if case .focus = before.phase { focused = true } else { focused = false }
      expect(onBreak == (focused && !holdsBreaks() || wasOnBreak), "a scheduled break starts only while focus runs and nothing holds it")
    case .skipBreak where wasOnBreak:
      let allowed: Bool
      switch before.settings.rules.skip {
      case .anytime: allowed = true
      case .after(let seconds): allowed = breakBegan.map { now >= $0.addingTimeInterval(TimeInterval(seconds)) } ?? false
      case .never: allowed = false
      }
      seen.insert(allowed ? "skip allowed" : "skip refused")
      expect(onBreak != allowed, "Skip ends a break exactly when the skip rule allows it")
    default:
      break
    }
  }

  mutating func checkReturned(_ before: BreakTimer, _ event: Event, wasOnBreak: Bool) -> Bool {
    guard case .returned(let away) = event else { return false }
    let counted = !wasOnBreak && before.settings.rules.awayCountsAsBreak
      && away >= TimeInterval(before.settings.seconds(of: upcoming(before)))
    if counted {
      seen.insert("away counted")
      expect(timer.focusElapsed(at: now) == 0, "time away counted as a break starts a fresh session")
      expect(timer.remaining(at: now) == TimeInterval(timer.settings.focusSeconds), "time away counted as a break gives a full focus session")
      expect(timer.pauseReasons == before.pauseReasons, "time away counted as a break keeps every pause reason")
    } else {
      expect(timer == before, "time away changes nothing unless it is on, no break runs, and it lasted the upcoming break")
    }
    return counted
  }

  mutating func checkSessionCount(_ before: BreakTimer, leftBreak: Bool, returnedCounted: Bool, onBreak: Bool) {
    if leftBreak, case .onBreak(let kind, _, _) = before.phase { take(kind) }
    if returnedCounted, case .returned(let away)? = trace.last?.1 {
      take(away >= TimeInterval(before.settings.longBreakSeconds) ? .long : upcoming(before))
    }
    expect(timer.sessionsDone < timer.settings.sessionsPerLongBreak, "sessionsDone stays below sessionsPerLongBreak")
    if !onBreak {
      expect(timer.upcomingBreak == upcoming(timer), "every sessionsPerLongBreak-th break taken is long")
    }
  }

  mutating func checkPostpone(_ before: BreakTimer, _ event: Event, wasOnBreak: Bool) {
    guard case .postpone = event else { return }
    let day = utc.startOfDay(for: now)
    let today = grantsByDay[day, default: 0]
    let rules = before.settings.rules
    let sessionRoom = rules.postponesPerSession.map { grantsThisSession < $0 } ?? true
    let dayRoom = rules.postponesPerDay.map { today < $0 } ?? true
    let granted = timer != before
    seen.insert(granted ? "postpone granted" : "postpone refused")
    if !wasOnBreak, sessionRoom, !dayRoom { seen.insert("day limit hit") }
    expect(granted == (!wasOnBreak && sessionRoom && dayRoom), "a postpone is granted exactly when no break runs and both limits have room")
    if granted {
      grantsThisSession += 1
      grantsByDay[day] = today + 1
    }
  }

  mutating func checkElapsed(newSession: Bool, onBreak: Bool) {
    if newSession { grantsThisSession = 0 }
    if onBreak {
      lastElapsed = 0
    } else {
      let elapsed = timer.focusElapsed(at: now)
      if !newSession { expect(elapsed >= lastElapsed, "focusElapsed never falls inside one focus session") }
      lastElapsed = elapsed
    }
  }

  mutating func checkTimedPauseEnds() {
    let reasons = timer.pauseReasons
    guard !reasons.isEmpty, reasons.allSatisfy({ timer.deadlines[$0] != nil }), let last = timer.deadlines.values.max() else { return }
    seen.insert("only timed reasons")
    var later = timer
    later.handle(.tick, at: max(now, last))
    expect(later.pauseReasons.isEmpty, "a pause held only by timed reasons ends at its last deadline")
  }

  func isOnBreak(_ timer: BreakTimer) -> Bool {
    if case .onBreak = timer.phase { return true }
    return false
  }
}

@Suite struct TimerProperties {
  static let seeds: Range<UInt64> = 0..<1500
  static let steps = 200

  @Test func randomEventSequencesKeepEveryRule() {
    var seen: Set<String> = []
    var failures: [String] = []
    for seed in Self.seeds {
      var random = SplitMix(state: seed)
      var walk = Walk(seed: seed, settings: random.settings())
      for _ in 0..<Self.steps where walk.failure == nil {
        walk.step(random.event(walk.timer), after: random.gap())
      }
      seen.formUnion(walk.seen)
      if let failure = walk.failure { failures.append(failure) }
      if failures.count == 3 { break }
    }
    for failure in failures { Issue.record("\(failure)") }
    let wanted: Set<String> = [
      "cooldown", "user deadline", "skip allowed", "skip refused", "away counted",
      "postpone granted", "postpone refused", "day limit hit", "only timed reasons",
      "break waited", "break started",
    ]
    #expect(wanted.subtracting(seen).isEmpty, "the walks never reached \(wanted.subtracting(seen).sorted())")
  }

  @Test func reminderPlansStayInsideTheSessionAndApart() {
    var random = SplitMix(state: 7)
    for _ in 0..<3000 {
      let focus = TimeInterval(random.within(1...3600)) + (random.chance(20) ? 0.5 : 0)
      let kinds = random.chance(50) ? ReminderKind.allCases : [random.pick(ReminderKind.allCases)]
      let reminders = kinds.map { Reminder(kind: $0, everySeconds: random.within(1...900)) }
      let offsets = NudgePlan.plan(focus: focus, reminders: reminders).map(\.offset)
      let marks = [0] + offsets + [focus]
      let apart = offsets.isEmpty || zip(marks, marks.dropFirst()).allSatisfy { $1 - $0 >= NudgePlan.cardSeconds - 1e-9 }
      #expect(apart, "focus \(focus), reminders \(reminders): \(offsets) has two marks closer than a card, or one outside the session")
      if !apart { return }
    }
  }

  @Test func loweringSessionsPerLongBreakKeepsTheCountBelowIt() {
    var timer = BreakTimer(settings: quick, now: start, calendar: utc)
    timer.handle(.startBreak, at: at(10))
    timer.handle(.skipBreak, at: at(11))
    timer.handle(.startBreak, at: at(20))
    timer.handle(.skipBreak, at: at(21))
    var fewer = quick
    fewer.sessionsPerLongBreak = 2
    timer.handle(.updateSettings(fewer), at: at(30))
    #expect(timer.sessionsDone < timer.settings.sessionsPerLongBreak)
    #expect(timer.upcomingBreak == .long)
  }
}

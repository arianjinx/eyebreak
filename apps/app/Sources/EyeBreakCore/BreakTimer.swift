import Foundation

/// When Skip may end a break.
public enum SkipRule: Equatable, Sendable {
  case anytime
  case after(seconds: Int)
  case never
}

/// How firm breaks are, and how the timer treats time away and automatic pauses.
public struct Rules: Equatable, Sendable {
  public var skip: SkipRule
  /// nil means no limit.
  public var postponesPerSession: Int?
  public var postponesPerDay: Int?
  /// Time away from the Mac at least as long as the upcoming break counts as that break.
  public var awayCountsAsBreak: Bool
  /// Seconds the timer stays paused after the last automatic pause ends. 0 is off.
  public var cooldownSeconds: Int

  public static let standard = Rules(skip: .anytime, postponesPerSession: nil, postponesPerDay: nil, awayCountsAsBreak: true, cooldownSeconds: 0)

  public init(skip: SkipRule, postponesPerSession: Int?, postponesPerDay: Int?, awayCountsAsBreak: Bool, cooldownSeconds: Int) {
    precondition(cooldownSeconds >= 0 && (postponesPerSession ?? 0) >= 0 && (postponesPerDay ?? 0) >= 0)
    self.skip = skip
    self.postponesPerSession = postponesPerSession
    self.postponesPerDay = postponesPerDay
    self.awayCountsAsBreak = awayCountsAsBreak
    self.cooldownSeconds = cooldownSeconds
  }
}

/// The lengths that drive the timer. Every value is a whole number of seconds, except `sessionsPerLongBreak`.
public struct Settings: Equatable, Sendable {
  public var focusSeconds: Int
  public var shortBreakSeconds: Int
  public var longBreakSeconds: Int
  public var sessionsPerLongBreak: Int
  /// Seconds of warning before a break, at most 60. 0 is off.
  public var warningSeconds: Int
  public var rules: Rules

  /// The 20-20-20 rule: 20 minutes of focus, a 20-second break, and a 5-minute break after every third session.
  public static let standard = Settings(focusSeconds: 20 * 60, shortBreakSeconds: 20, longBreakSeconds: 5 * 60, sessionsPerLongBreak: 3)

  public init(
    focusSeconds: Int, shortBreakSeconds: Int, longBreakSeconds: Int, sessionsPerLongBreak: Int,
    warningSeconds: Int = 0, rules: Rules = .standard
  ) {
    precondition(focusSeconds > 0 && shortBreakSeconds > 0 && longBreakSeconds > 0 && sessionsPerLongBreak > 0)
    precondition((0...60).contains(warningSeconds))
    self.focusSeconds = focusSeconds
    self.shortBreakSeconds = shortBreakSeconds
    self.longBreakSeconds = longBreakSeconds
    self.sessionsPerLongBreak = sessionsPerLongBreak
    self.warningSeconds = warningSeconds
    self.rules = rules
  }

  public func seconds(of kind: BreakKind) -> Int {
    switch kind {
    case .short: shortBreakSeconds
    case .long: longBreakSeconds
    }
  }
}

public enum BreakKind: Equatable, Sendable {
  case short, long
}

/// Why the timer stopped. The timer runs again only when every reason is gone.
public enum PauseReason: Hashable, Sendable, CaseIterable {
  case user, locked, asleep
  /// Nobody has touched the Mac for a while, with the screen still on.
  case away
  case meeting, video, screenShare, game, app, calendar, focusMode
  case offHours
  /// The short wait after the last automatic pause ends.
  case cooldown

  /// Pauses the app starts and ends on its own when it sees a meeting, a video, a game and the like.
  public var isAutomatic: Bool {
    switch self {
    case .meeting, .video, .screenShare, .game, .app, .calendar, .focusMode: true
    case .user, .locked, .asleep, .away, .offHours, .cooldown: false
    }
  }
}

public enum Phase: Equatable, Sendable {
  case focus(due: Date, elapsedBefore: TimeInterval, since: Date)
  case onBreak(BreakKind, started: Date, ends: Date)
  case paused(remaining: TimeInterval, elapsed: TimeInterval, reasons: Set<PauseReason>)
}

public enum Event: Equatable, Sendable {
  case tick
  case startBreak
  case startLongBreak
  /// A fresh focus session from now, keeping any pause. The break count stays.
  case restart
  /// A break set for a time of day. It starts only while focus runs.
  case scheduledBreak
  case skipBreak
  case postpone(seconds: Int)
  case pause(PauseReason)
  /// A user pause that ends on its own after `seconds`.
  case pauseFor(seconds: Int)
  case resume(PauseReason)
  /// The person came back after `seconds` away from the Mac.
  case returned(awaySeconds: TimeInterval)
  case updateSettings(Settings)
  /// The person is busy in a way a break must not cut off, such as talking into the microphone.
  /// Focus keeps counting, and a due break waits.
  case hold
  /// The person is free again. A due break waits `BreakTimer.graceSeconds` more, in case they are not done.
  case release
}

/// Whether a due break may start. It stands beside the phase, so a hold outlives pauses and sessions.
public enum Hold: Equatable, Sendable {
  case free
  case held
  case grace(ends: Date)
}

/// The focus and break cycle. It never reads the clock: every event comes with the time it happened.
public struct BreakTimer: Equatable, Sendable {
  public private(set) var settings: Settings
  public private(set) var phase: Phase
  public private(set) var sessionsDone: Int
  public private(set) var hold = Hold.free
  /// Pause reasons that end on their own, and when. Every key is also a reason of the paused phase.
  public private(set) var deadlines: [PauseReason: Date] = [:]
  public private(set) var postponesThisSession = 0
  public private(set) var postponesToday = 0
  /// How long the hold must stay released before a due break starts.
  public static let graceSeconds: TimeInterval = 5
  public static let typingLimit: TimeInterval = 60
  private var postponeDay = 0
  private let calendar: Calendar

  public init(settings: Settings = .standard, now: Date, calendar: Calendar = .current) {
    self.settings = settings
    self.sessionsDone = 0
    self.calendar = calendar
    self.phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
  }

  /// The kind of the next break, or of the break running now.
  public var upcomingBreak: BreakKind {
    if case .onBreak(let kind, _, _) = phase { return kind }
    return sessionsDone + 1 >= settings.sessionsPerLongBreak ? .long : .short
  }

  /// Seconds until the current phase ends. A paused timer reports the focus time it has left.
  public func remaining(at now: Date) -> TimeInterval {
    switch phase {
    case .focus(let due, _, _): max(0, due.timeIntervalSince(now))
    case .onBreak(_, _, let ends): max(0, ends.timeIntervalSince(now))
    case .paused(let remaining, _, _): remaining
    }
  }

  /// Seconds of focus in the current session, without the time spent paused.
  public func focusElapsed(at now: Date) -> TimeInterval {
    switch phase {
    case .focus(_, let before, let since): before + max(0, now.timeIntervalSince(since))
    case .onBreak: 0
    case .paused(_, let elapsed, _): elapsed
    }
  }

  public var pauseReasons: Set<PauseReason> {
    if case .paused(_, _, let reasons) = phase { return reasons }
    return []
  }

  /// The next moment a pause ends on its own.
  public var nextDeadline: Date? { deadlines.values.min() }

  /// Whether a break is due but waits for a hold or its grace period.
  public func isWaiting(at now: Date) -> Bool {
    guard case .focus(let due, _, _) = phase, now >= due else { return false }
    return holdsBreaks(at: now)
  }

  private func holdsBreaks(at now: Date) -> Bool {
    switch hold {
    case .free: false
    case .held: true
    case .grace(let ends): now < ends
    }
  }

  /// Whether a due break should wait for the person to finish typing: a key went down in the last 2 seconds,
  /// and the break is at most `typingLimit` late.
  public func waitsForTyping(keyIdle: TimeInterval, breakTime: Bool = false, at now: Date) -> Bool {
    guard case .focus(let due, _, _) = phase, breakTime || now >= due else { return false }
    return keyIdle < 2 && now.timeIntervalSince(due) < Self.typingLimit
  }

  /// Seconds left of the warning before a break, or nil outside it.
  public func warning(at now: Date) -> TimeInterval? {
    guard settings.warningSeconds > 0, case .focus = phase else { return nil }
    let left = remaining(at: now)
    return left > 0 && left <= TimeInterval(settings.warningSeconds) ? left : nil
  }

  /// When Skip works in the running break: now or later, or nil when it never does or no break runs.
  public var skipAvailableAt: Date? {
    guard case .onBreak(_, let started, _) = phase else { return nil }
    switch settings.rules.skip {
    case .anytime: return started
    case .after(let seconds): return started.addingTimeInterval(TimeInterval(seconds))
    case .never: return nil
    }
  }

  public func canSkip(at now: Date) -> Bool {
    skipAvailableAt.map { now >= $0 } ?? false
  }

  public func canPostpone(at now: Date) -> Bool {
    if case .onBreak = phase { return false }
    let today = day(of: now) == postponeDay ? postponesToday : 0
    let rules = settings.rules
    let sessionOK = rules.postponesPerSession.map { postponesThisSession < $0 } ?? true
    let dayOK = rules.postponesPerDay.map { today < $0 } ?? true
    return sessionOK && dayOK
  }

  public mutating func handle(_ event: Event, at now: Date) {
    switch event {
    case .tick:
      tick(at: now)
    case .startBreak, .startLongBreak:
      if case .onBreak = phase { return }
      beginBreak(event == .startLongBreak ? .long : nil, at: now)
    case .restart:
      restart(at: now)
    case .scheduledBreak:
      scheduledBreak(at: now)
    case .skipBreak:
      if canSkip(at: now) { endBreak(at: now) }
    case .postpone(let seconds):
      postpone(seconds, at: now)
    case .pause(let reason):
      pause(reason, at: now)
    case .pauseFor(let seconds):
      pause(.user, at: now)
      deadlines[.user] = now.addingTimeInterval(TimeInterval(seconds))
    case .resume(let reason):
      resume(reason, at: now)
    case .returned(let away):
      returned(away: away, at: now)
    case .updateSettings(let new):
      apply(new, at: now)
    case .hold:
      hold = .held
    case .release:
      if hold == .held { hold = .grace(ends: now.addingTimeInterval(Self.graceSeconds)) }
    }
  }

  /// Starts the break, or makes it due now when a hold is on.
  private mutating func scheduledBreak(at now: Date) {
    guard case .focus(let due, let before, let since) = phase else { return }
    guard holdsBreaks(at: now) else { return beginBreak(at: now) }
    phase = .focus(due: min(due, now), elapsedBefore: before, since: since)
  }

  private mutating func tick(at now: Date) {
    switch phase {
    case .focus(let due, _, _) where now >= due && !holdsBreaks(at: now):
      beginBreak(at: now)
    case .onBreak(_, _, let ends) where now >= ends:
      endBreak(at: now)
    case .paused:
      for (reason, deadline) in deadlines.sorted(by: { $0.value < $1.value }) where now >= deadline {
        resume(reason, at: now)
      }
    case .focus, .onBreak:
      break
    }
  }

  private mutating func restart(at now: Date) {
    postponesThisSession = 0
    switch phase {
    case .focus, .onBreak:
      deadlines = [:]
      phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
    case .paused(_, _, let reasons):
      phase = .paused(remaining: TimeInterval(settings.focusSeconds), elapsed: 0, reasons: reasons)
    }
  }

  private mutating func postpone(_ seconds: Int, at now: Date) {
    guard canPostpone(at: now) else { return }
    switch phase {
    case .focus(let due, let before, let since):
      countPostpone(at: now)
      phase = .focus(due: due.addingTimeInterval(TimeInterval(seconds)), elapsedBefore: before, since: since)
    case .paused(let remaining, let elapsed, let reasons):
      countPostpone(at: now)
      phase = .paused(remaining: remaining + TimeInterval(seconds), elapsed: elapsed, reasons: reasons)
    case .onBreak:
      break
    }
  }

  private mutating func pause(_ reason: PauseReason, at now: Date) {
    switch phase {
    case .focus:
      phase = .paused(remaining: remaining(at: now), elapsed: focusElapsed(at: now), reasons: [reason])
    case .onBreak:
      endBreak(at: now)
      pause(reason, at: now)
    case .paused(let remaining, let elapsed, var reasons):
      if reason.isAutomatic { drop(.cooldown, from: &reasons) }
      if reason == .user { deadlines[.user] = nil }
      reasons.insert(reason)
      phase = .paused(remaining: remaining, elapsed: elapsed, reasons: reasons)
    }
  }

  private mutating func resume(_ reason: PauseReason, at now: Date) {
    guard case .paused(let remaining, let elapsed, var reasons) = phase, reasons.contains(reason) else { return }
    drop(reason, from: &reasons)
    let cooldown = settings.rules.cooldownSeconds
    if reason.isAutomatic, cooldown > 0, !reasons.contains(where: \.isAutomatic) {
      reasons.insert(.cooldown)
      deadlines[.cooldown] = now.addingTimeInterval(TimeInterval(cooldown))
    }
    phase = reasons.isEmpty
      ? .focus(due: now.addingTimeInterval(remaining), elapsedBefore: elapsed, since: now)
      : .paused(remaining: remaining, elapsed: elapsed, reasons: reasons)
  }

  private mutating func returned(away: TimeInterval, at now: Date) {
    guard countsAsBreak(away) else { return }
    switch phase {
    case .focus:
      endSession(away: away)
      phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
    case .paused(_, _, let reasons):
      endSession(away: away)
      phase = .paused(remaining: TimeInterval(settings.focusSeconds), elapsed: 0, reasons: reasons)
    case .onBreak:
      break
    }
  }

  /// Counts time away as the break it was long enough to be: a long one starts the count over.
  private mutating func endSession(away: TimeInterval) {
    endSession()
    if away >= TimeInterval(settings.longBreakSeconds) { sessionsDone = 0 }
  }

  private func countsAsBreak(_ away: TimeInterval) -> Bool {
    settings.rules.awayCountsAsBreak && away >= TimeInterval(settings.seconds(of: upcomingBreak))
  }

  private mutating func drop(_ reason: PauseReason, from reasons: inout Set<PauseReason>) {
    reasons.remove(reason)
    deadlines[reason] = nil
  }

  private mutating func countPostpone(at now: Date) {
    let today = day(of: now)
    if today != postponeDay { postponeDay = today; postponesToday = 0 }
    postponesToday += 1
    postponesThisSession += 1
  }

  private func day(of date: Date) -> Int {
    calendar.ordinality(of: .day, in: .era, for: date) ?? 0
  }

  private mutating func beginBreak(_ kind: BreakKind? = nil, at now: Date) {
    let kind = kind ?? upcomingBreak
    deadlines = [:]
    phase = .onBreak(kind, started: now, ends: now.addingTimeInterval(TimeInterval(settings.seconds(of: kind))))
  }

  private mutating func endBreak(at now: Date) {
    endSession()
    phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
  }

  /// Counts the upcoming or running break as taken.
  private mutating func endSession() {
    sessionsDone = upcomingBreak == .long ? 0 : min(sessionsDone + 1, settings.sessionsPerLongBreak - 1)
    postponesThisSession = 0
  }

  private mutating func apply(_ new: Settings, at now: Date) {
    settings = new
    sessionsDone = min(sessionsDone, new.sessionsPerLongBreak - 1)
    let left = max(0, TimeInterval(new.focusSeconds) - focusElapsed(at: now))
    switch phase {
    case .focus(_, let before, let since):
      phase = .focus(due: now.addingTimeInterval(left), elapsedBefore: before, since: since)
    case .paused(_, let elapsed, let reasons):
      phase = .paused(remaining: left, elapsed: elapsed, reasons: reasons)
    case .onBreak:
      break
    }
  }
}

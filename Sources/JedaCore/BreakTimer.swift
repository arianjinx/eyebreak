import Foundation

/// The lengths that drive the timer. Every value is a whole number of seconds, except `sessionsPerLongBreak`.
public struct Settings: Equatable, Sendable {
  public var focusSeconds: Int
  public var shortBreakSeconds: Int
  public var longBreakSeconds: Int
  public var sessionsPerLongBreak: Int

  /// The 20-20-20 rule: 20 minutes of focus, a 20-second break, and a 5-minute break after every third session.
  public static let standard = Settings(focusSeconds: 20 * 60, shortBreakSeconds: 20, longBreakSeconds: 5 * 60, sessionsPerLongBreak: 3)

  public init(focusSeconds: Int, shortBreakSeconds: Int, longBreakSeconds: Int, sessionsPerLongBreak: Int) {
    precondition(focusSeconds > 0 && shortBreakSeconds > 0 && longBreakSeconds > 0 && sessionsPerLongBreak > 0)
    self.focusSeconds = focusSeconds
    self.shortBreakSeconds = shortBreakSeconds
    self.longBreakSeconds = longBreakSeconds
    self.sessionsPerLongBreak = sessionsPerLongBreak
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
public enum PauseReason: Hashable, Sendable {
  case user, locked, asleep
}

public enum Phase: Equatable, Sendable {
  case focus(due: Date, elapsedBefore: TimeInterval, since: Date)
  case onBreak(BreakKind, ends: Date)
  case paused(remaining: TimeInterval, elapsed: TimeInterval, reasons: Set<PauseReason>)
}

public enum Event: Equatable, Sendable {
  case tick
  case startBreak
  case skipBreak
  case postpone(seconds: Int)
  case pause(PauseReason)
  case resume(PauseReason)
  case updateSettings(Settings)
}

/// The focus and break cycle. It never reads the clock: every event comes with the time it happened.
public struct BreakTimer: Equatable, Sendable {
  public private(set) var settings: Settings
  public private(set) var phase: Phase
  public private(set) var sessionsDone: Int

  public init(settings: Settings = .standard, now: Date) {
    self.settings = settings
    self.sessionsDone = 0
    self.phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
  }

  /// The kind of the next break, or of the break running now.
  public var upcomingBreak: BreakKind {
    if case .onBreak(let kind, _) = phase { return kind }
    return sessionsDone + 1 >= settings.sessionsPerLongBreak ? .long : .short
  }

  /// Seconds until the current phase ends. A paused timer reports the focus time it has left.
  public func remaining(at now: Date) -> TimeInterval {
    switch phase {
    case .focus(let due, _, _): max(0, due.timeIntervalSince(now))
    case .onBreak(_, let ends): max(0, ends.timeIntervalSince(now))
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

  public mutating func handle(_ event: Event, at now: Date) {
    switch (event, phase) {
    case (.tick, .focus(let due, _, _)) where now >= due:
      beginBreak(at: now)
    case (.tick, .onBreak(_, let ends)) where now >= ends:
      endBreak(at: now)
    case (.tick, _):
      break

    case (.startBreak, .onBreak):
      break
    case (.startBreak, _):
      beginBreak(at: now)

    case (.skipBreak, .onBreak):
      endBreak(at: now)
    case (.skipBreak, _):
      break

    case (.postpone(let seconds), .focus(let due, let before, let since)):
      phase = .focus(due: due.addingTimeInterval(TimeInterval(seconds)), elapsedBefore: before, since: since)
    case (.postpone(let seconds), .paused(let remaining, let elapsed, let reasons)):
      phase = .paused(remaining: remaining + TimeInterval(seconds), elapsed: elapsed, reasons: reasons)
    case (.postpone, .onBreak):
      break

    case (.pause(let reason), .focus):
      phase = .paused(remaining: remaining(at: now), elapsed: focusElapsed(at: now), reasons: [reason])
    case (.pause(let reason), .onBreak):
      endBreak(at: now)
      handle(.pause(reason), at: now)
    case (.pause(let reason), .paused(let remaining, let elapsed, let reasons)):
      phase = .paused(remaining: remaining, elapsed: elapsed, reasons: reasons.union([reason]))

    case (.resume(let reason), .paused(let remaining, let elapsed, var reasons)):
      reasons.remove(reason)
      phase = reasons.isEmpty
        ? .focus(due: now.addingTimeInterval(remaining), elapsedBefore: elapsed, since: now)
        : .paused(remaining: remaining, elapsed: elapsed, reasons: reasons)
    case (.resume, _):
      break

    case (.updateSettings(let new), _):
      apply(new, at: now)
    }
  }

  private mutating func beginBreak(at now: Date) {
    let kind = upcomingBreak
    phase = .onBreak(kind, ends: now.addingTimeInterval(TimeInterval(settings.seconds(of: kind))))
  }

  private mutating func endBreak(at now: Date) {
    guard case .onBreak(let kind, _) = phase else { preconditionFailure("endBreak outside a break") }
    sessionsDone = kind == .long ? 0 : sessionsDone + 1
    phase = .focus(due: now.addingTimeInterval(TimeInterval(settings.focusSeconds)), elapsedBefore: 0, since: now)
  }

  private mutating func apply(_ new: Settings, at now: Date) {
    settings = new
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

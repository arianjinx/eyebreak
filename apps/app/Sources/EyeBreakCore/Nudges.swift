import Foundation

public enum ReminderKind: Int, CaseIterable, Sendable {
  case blink, posture
}

/// A reminder that is switched on, and how often it should show during focus.
public struct Reminder: Equatable, Sendable {
  public var kind: ReminderKind
  public var everySeconds: Int

  public init(kind: ReminderKind, everySeconds: Int) {
    precondition(everySeconds > 0)
    self.kind = kind
    self.everySeconds = everySeconds
  }
}

/// One reminder shown `offset` seconds into a focus session.
public struct Nudge: Equatable, Sendable {
  public let offset: TimeInterval
  public let kind: ReminderKind
}

/// Where reminders land in one focus session.
///
/// Each reminder spreads evenly over the session, with the break as its last slot, so it never shows
/// right before or right after a break. A reminder never shows less often than asked. When two reminders
/// would land within `clashGap` of each other, the rarer one moves to the middle of the nearest gap.
/// A reminder with no room left, at intervals too short for its card, is dropped.
public enum NudgePlan {
  public static let clashGap: TimeInterval = 30
  /// The longest a reminder card stays on screen. No two reminders ever come closer than this.
  public static let cardSeconds: TimeInterval = 5

  public static func plan(focus: TimeInterval, reminders: [Reminder]) -> [Nudge] {
    guard focus > 0 else { return [] }
    let ordered = reminders.sorted { ($0.everySeconds, $0.kind.rawValue) < ($1.everySeconds, $1.kind.rawValue) }
    guard let densest = ordered.first else { return [] }
    let gap = max(cardSeconds, min(clashGap, spacing(focus: focus, every: densest.everySeconds) / 2))
    var taken: [TimeInterval] = [0, focus]
    var nudges: [Nudge] = []
    for reminder in ordered {
      for wanted in slots(focus: focus, every: reminder.everySeconds) {
        guard let offset = place(wanted, among: taken, gap: gap) else { continue }
        taken.insert(offset, at: taken.firstIndex { $0 > offset } ?? taken.endIndex)
        nudges.append(Nudge(offset: offset, kind: reminder.kind))
      }
    }
    return nudges.sorted { $0.offset < $1.offset }
  }

  static func slots(focus: TimeInterval, every: Int) -> [TimeInterval] {
    let step = spacing(focus: focus, every: every)
    return (1..<Int((focus / step).rounded())).map { TimeInterval($0) * step }
  }

  static func spacing(focus: TimeInterval, every: Int) -> TimeInterval {
    focus / TimeInterval(max(2, Int((focus / TimeInterval(every)).rounded(.up))))
  }

  /// `taken` is sorted. Returns `wanted`, the midpoint of a gap beside the slot it clashes with, or nil.
  private static func place(_ wanted: TimeInterval, among taken: [TimeInterval], gap: TimeInterval) -> TimeInterval? {
    guard let clash = taken.firstIndex(where: { abs($0 - wanted) < gap }) else { return wanted }
    let sides = [clash - 1, clash].filter { $0 >= 0 && $0 + 1 < taken.count }
    let midpoints = sides
      .filter { taken[$0 + 1] - taken[$0] >= 2 * gap }
      .map { (taken[$0] + taken[$0 + 1]) / 2 }
    return midpoints.min { abs($0 - wanted) < abs($1 - wanted) }
  }
}

/// Which reminders are due, measured in focus time, so they wait through pauses and never show on a break.
/// With `whilePaused`, a pause the person can see (not locked, not asleep, not away) keeps each reminder at its own interval.
public struct NudgeClock: Equatable, Sendable {
  private var shownThrough: TimeInterval = 0
  private var pauseStart: Date?
  private var pauseShown: TimeInterval = 0

  public init() {}

  /// The kinds due now. Each is marked shown, and several missed slots of one kind show once.
  public mutating func due(_ timer: BreakTimer, reminders: [Reminder], whilePaused: Bool = false, at now: Date) -> [ReminderKind] {
    let elapsed = timer.focusElapsed(at: now)
    if elapsed < shownThrough { shownThrough = 0 }
    if let start = visiblePauseStart(timer, at: now) {
      let paused = now.timeIntervalSince(start)
      defer { pauseShown = paused }
      guard whilePaused else { return [] }
      return reminders.filter { slot(paused, $0) > slot(pauseShown, $0) }.map(\.kind)
    }
    guard case .focus = timer.phase else { return [] }
    let plan = NudgePlan.plan(focus: elapsed + timer.remaining(at: now), reminders: reminders)
    let kinds = plan.filter { $0.offset > shownThrough && $0.offset <= elapsed }.map(\.kind)
    shownThrough = elapsed
    return ReminderKind.allCases.filter(kinds.contains)
  }

  /// The moment the next reminder is due, or nil when none is due before the session ends.
  public func next(_ timer: BreakTimer, reminders: [Reminder], whilePaused: Bool = false, at now: Date) -> Date? {
    if case .paused(_, _, let reasons) = timer.phase {
      guard whilePaused, let pauseStart, reasons.isDisjoint(with: Self.unseen) else { return nil }
      return reminders.map { pauseStart.addingTimeInterval(TimeInterval((slot(pauseShown, $0) + 1) * $0.everySeconds)) }.min()
    }
    guard case .focus = timer.phase else { return nil }
    let elapsed = timer.focusElapsed(at: now)
    let plan = NudgePlan.plan(focus: elapsed + timer.remaining(at: now), reminders: reminders)
    guard let next = plan.first(where: { $0.offset > shownThrough }) else { return nil }
    return now.addingTimeInterval(max(0, next.offset - elapsed))
  }

  private static let unseen: Set<PauseReason> = [.locked, .asleep, .away]

  private mutating func visiblePauseStart(_ timer: BreakTimer, at now: Date) -> Date? {
    guard case .paused(_, _, let reasons) = timer.phase, reasons.isDisjoint(with: Self.unseen) else {
      pauseStart = nil
      pauseShown = 0
      return nil
    }
    if pauseStart == nil { pauseStart = now; pauseShown = 0 }
    return pauseStart
  }

  private func slot(_ paused: TimeInterval, _ reminder: Reminder) -> Int {
    Int(paused / TimeInterval(reminder.everySeconds))
  }
}

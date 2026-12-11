import Foundation

/// Times of day, as minutes after midnight, and the next one to come.
public enum DailyTimes {
  public static func next(after now: Date, minutes: [Int], calendar: Calendar) -> Date? {
    minutes.compactMap { minute in
      calendar.nextDate(
        after: now, matching: DateComponents(hour: minute / 60, minute: minute % 60, second: 0),
        matchingPolicy: .nextTime)
    }.min()
  }
}

/// The weekly hours the timer runs: the same start and end on each chosen weekday.
public struct WorkHours: Equatable, Sendable {
  /// Calendar weekdays: 1 is Sunday, 7 is Saturday.
  public var weekdays: Set<Int>
  public var startMinute: Int
  public var endMinute: Int

  public static let weekdaysNineToFive = WorkHours(weekdays: [2, 3, 4, 5, 6], startMinute: 9 * 60, endMinute: 17 * 60)

  public init(weekdays: Set<Int>, startMinute: Int, endMinute: Int) {
    precondition(weekdays.isSubset(of: 1...7) && 0 <= startMinute && startMinute < endMinute && endMinute <= 24 * 60)
    self.weekdays = weekdays
    self.startMinute = startMinute
    self.endMinute = endMinute
  }

  public func isWorking(at date: Date, calendar: Calendar) -> Bool {
    let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
    let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    return weekdays.contains(parts.weekday ?? 0) && (startMinute..<endMinute).contains(minute)
  }

  /// The next moment working hours start or stop, within the coming week.
  public func nextChange(after now: Date, calendar: Calendar) -> Date? {
    let working = isWorking(at: now, calendar: calendar)
    var candidates: [Date] = []
    for minute in [startMinute, endMinute] {
      var from = now
      for _ in 0..<8 {
        let parts = DateComponents(hour: minute / 60 % 24, minute: minute % 60, second: 0)
        guard let next = calendar.nextDate(after: from, matching: parts, matchingPolicy: .nextTime) else { break }
        candidates.append(next)
        from = next
      }
    }
    return candidates.sorted().first { isWorking(at: $0, calendar: calendar) != working }
  }
}

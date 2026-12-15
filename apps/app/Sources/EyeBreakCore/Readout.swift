import Foundation

/// Text for the menubar and the menu, and the next moment that text changes.
public enum Readout {
  /// The menubar title: whole minutes, rounded up, above 60 seconds, and seconds from 60 down.
  public static func title(_ timer: BreakTimer, at now: Date) -> String {
    if case .paused = timer.phase { return "Paused" }
    let seconds = wholeSeconds(timer.remaining(at: now))
    return seconds > 60 ? "\((seconds + 59) / 60)m" : "\(seconds)s"
  }

  /// The next moment the title or the overlay changes, or nil when nothing changes until the next event.
  /// A break redraws every second for the overlay's countdown.
  public static func nextRedraw(_ timer: BreakTimer, after now: Date) -> Date? {
    let seconds = wholeSeconds(timer.remaining(at: now))
    switch timer.phase {
    case .paused:
      return nil
    case .onBreak(_, _, let ends):
      return ends.addingTimeInterval(-TimeInterval(seconds - 1))
    case .focus(let due, _, _):
      let nextShown = seconds > 60 ? max(60, ((seconds + 59) / 60 - 1) * 60) : seconds - 1
      return due.addingTimeInterval(-TimeInterval(nextShown))
    }
  }

  /// A countdown clock: "01:51", or "1:02:03" past an hour.
  public static func clock(_ interval: TimeInterval) -> String {
    let total = wholeSeconds(interval)
    let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
    return hours > 0
      ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
      : String(format: "%02d:%02d", minutes, seconds)
  }

  /// A length in words: "20 secs", "1 min", "5 mins".
  public static func length(seconds: Int) -> String {
    if seconds < 60 { return seconds == 1 ? "1 sec" : "\(seconds) secs" }
    let minutes = seconds / 60
    return minutes == 1 ? "1 min" : "\(minutes) mins"
  }

  public static func name(_ kind: BreakKind) -> String {
    switch kind {
    case .short: "Short"
    case .long: "Long"
    }
  }

  static func wholeSeconds(_ interval: TimeInterval) -> Int {
    Int(max(0, interval).rounded(.up))
  }
}

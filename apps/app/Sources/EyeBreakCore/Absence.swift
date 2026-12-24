import Foundation

/// Tells when the person left the Mac and came back, from how long the keyboard and mouse have been still.
/// A lock or sleep starts an absence at once; a still Mac starts one after `threshold`.
/// Either way it began at the last input, so the minutes before the screen locks count as rest too.
public struct Absence: Equatable, Sendable {
  /// Long enough that reading a page without touching anything is not an absence.
  public static let threshold: TimeInterval = 180

  public private(set) var since: Date?

  public init() {}

  /// Starts the absence at the last input. One already running keeps its start.
  public mutating func leave(idle: TimeInterval, at now: Date) {
    if since == nil { since = now.addingTimeInterval(-max(0, idle)) }
  }

  /// Ends the absence and returns how long it lasted, or nil when there was none.
  public mutating func comeBack(at now: Date) -> TimeInterval? {
    defer { since = nil }
    return since.map { max(0, now.timeIntervalSince($0)) }
  }
}

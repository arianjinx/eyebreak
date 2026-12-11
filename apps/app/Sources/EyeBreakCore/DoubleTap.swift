import Foundation

/// Two presses of the same key within `window` seconds. The overlay skips a break on Esc pressed twice.
public struct DoubleTap: Equatable, Sendable {
  public let window: TimeInterval
  private var firstPress: Date?

  public init(window: TimeInterval = 2) {
    precondition(window > 0)
    self.window = window
  }

  /// Records a press and returns true when it completes a double tap. A completed double tap starts over.
  public mutating func press(at now: Date) -> Bool {
    if isWaiting(at: now) {
      firstPress = nil
      return true
    }
    firstPress = now
    return false
  }

  /// True while one press waits for its second.
  public func isWaiting(at now: Date) -> Bool {
    guard let firstPress else { return false }
    return now.timeIntervalSince(firstPress) < window
  }
}

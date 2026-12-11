import Foundation
import Testing
@testable import EyeBreakCore

@Suite struct DoubleTapping {
  @Test func twoPressesInsideTheWindowComplete() {
    var tap = DoubleTap()
    #expect(tap.press(at: at(0)) == false)
    #expect(tap.isWaiting(at: at(1)))
    #expect(tap.press(at: at(1.9)) == true)
  }

  @Test func aSlowSecondPressStartsOver() {
    var tap = DoubleTap()
    _ = tap.press(at: at(0))
    #expect(tap.isWaiting(at: at(2)) == false)
    #expect(tap.press(at: at(2)) == false)
    #expect(tap.press(at: at(3)) == true)
  }

  @Test func aCompletedDoubleTapNeedsTwoNewPresses() {
    var tap = DoubleTap()
    _ = tap.press(at: at(0))
    _ = tap.press(at: at(0.5))
    #expect(tap.isWaiting(at: at(0.6)) == false)
    #expect(tap.press(at: at(0.7)) == false)
  }
}

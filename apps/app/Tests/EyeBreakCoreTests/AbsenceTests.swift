import Foundation
import Testing
@testable import EyeBreakCore

@Suite struct Leaving {
  @Test func anAbsenceStartsAtTheLastInputNotAtTheLock() {
    var absence = Absence()
    absence.leave(idle: 600, at: at(1000))
    #expect(absence.comeBack(at: at(1060)) == 660)
    #expect(absence.comeBack(at: at(1070)) == nil)
  }

  @Test func lockingAfterTheMacWentStillKeepsTheEarlierStart() {
    var absence = Absence()
    absence.leave(idle: 180, at: at(500))
    absence.leave(idle: 0, at: at(900))
    #expect(absence.comeBack(at: at(1000)) == 680)
  }
}

import Foundation
import Testing
@testable import EyeBreakCore

let blink5 = Reminder(kind: .blink, everySeconds: 300)
let posture10 = Reminder(kind: .posture, everySeconds: 600)

func shape(_ nudges: [Nudge]) -> [String] {
  nudges.map { "\($0.kind == .blink ? "b" : "p")\(Int($0.offset))" }
}

@Suite struct Planning {
  @Test func defaultsInterleaveWithoutTouchingTheBreak() {
    let plan = NudgePlan.plan(focus: 1200, reminders: [posture10, blink5])
    #expect(shape(plan) == ["b300", "p450", "b600", "b900"])
  }

  @Test func oneReminderSpreadsEvenlyWithTheBreakAsItsLastSlot() {
    #expect(shape(NudgePlan.plan(focus: 1200, reminders: [blink5])) == ["b300", "b600", "b900"])
    #expect(shape(NudgePlan.plan(focus: 1200, reminders: [posture10])) == ["p600"])
  }

  @Test func anUnevenIntervalShowsSlightlyMoreOftenNeverLess() {
    let plan = NudgePlan.plan(focus: 1200, reminders: [Reminder(kind: .blink, everySeconds: 420)])
    #expect(shape(plan) == ["b400", "b800"])
  }

  @Test func anIntervalLongerThanTheSessionShowsOnceInTheMiddle() {
    let plan = NudgePlan.plan(focus: 1200, reminders: [Reminder(kind: .posture, everySeconds: 1800)])
    #expect(shape(plan) == ["p600"])
  }

  @Test func equalIntervalsAlternate() {
    let plan = NudgePlan.plan(focus: 1200, reminders: [blink5, Reminder(kind: .posture, everySeconds: 300)])
    #expect(shape(plan) == ["p150", "b300", "p450", "b600", "p750", "b900"])
  }

  @Test(arguments: [10, 30, 45, 60], [1, 2, 3, 6])
  func shortIntervalsNeverPutTwoCardsOnScreenAtOnce(focus: Int, every: Int) {
    let reminders = [Reminder(kind: .blink, everySeconds: every), Reminder(kind: .posture, everySeconds: every * 2)]
    let offsets = [0] + NudgePlan.plan(focus: TimeInterval(focus), reminders: reminders).map(\.offset) + [TimeInterval(focus)]
    let gaps = zip(offsets, offsets.dropFirst()).map { $1 - $0 }
    #expect(gaps.allSatisfy { $0 >= NudgePlan.cardSeconds }, "focus \(focus) every \(every): \(offsets)")
  }

  @Test func noRemindersNoPlan() {
    #expect(NudgePlan.plan(focus: 1200, reminders: []).isEmpty)
  }

  @Test(arguments: [300, 600, 1200, 1500, 2400, 3600], [60, 120, 180, 300, 600, 900])
  func nudgesNeverClashWithEachOtherOrTheBreak(focus: Int, posture: Int) {
    for blink in [60, 120, 180, 300] {
      let reminders = [Reminder(kind: .blink, everySeconds: blink), Reminder(kind: .posture, everySeconds: posture)]
      let plan = NudgePlan.plan(focus: TimeInterval(focus), reminders: reminders)
      #expect(Set(plan.map(\.kind)) == [.blink, .posture], "focus \(focus) blink \(blink) posture \(posture)")
      let offsets = [0] + plan.map(\.offset) + [TimeInterval(focus)]
      let gaps = zip(offsets, offsets.dropFirst()).map { $1 - $0 }
      #expect(gaps.allSatisfy { $0 >= 30 }, "focus \(focus) blink \(blink) posture \(posture): \(offsets)")
    }
  }
}

@Suite struct NudgeTiming {
  let reminders = [blink5, posture10]

  @Test func eachNudgeShowsOnceWhenItsFocusTimeArrives() {
    let timer = BreakTimer(now: start)
    var clock = NudgeClock()
    #expect(clock.next(timer, reminders: reminders, at: start) == at(300))
    #expect(clock.due(timer, reminders: reminders, at: at(299)).isEmpty)
    #expect(clock.due(timer, reminders: reminders, at: at(300)) == [.blink])
    #expect(clock.due(timer, reminders: reminders, at: at(301)).isEmpty)
    #expect(clock.next(timer, reminders: reminders, at: at(301)) == at(450))
    #expect(clock.due(timer, reminders: reminders, at: at(450)) == [.posture])
  }

  @Test func missedSlotsShowEachKindOnce() {
    let timer = BreakTimer(now: start)
    var clock = NudgeClock()
    #expect(clock.due(timer, reminders: reminders, at: at(1000)) == [.blink, .posture])
  }

  @Test func aPauseHoldsTheNextNudge() {
    var timer = BreakTimer(now: start)
    var clock = NudgeClock()
    timer.handle(.pause(.locked), at: at(200))
    #expect(clock.due(timer, reminders: reminders, at: at(5000)).isEmpty)
    #expect(clock.next(timer, reminders: reminders, at: at(5000)) == nil)
    timer.handle(.resume(.locked), at: at(5000))
    #expect(clock.next(timer, reminders: reminders, at: at(5000)) == at(5100))
  }

  @Test func aBreakShowsNothingAndTheNextSessionStartsOver() {
    var timer = BreakTimer(now: start)
    var clock = NudgeClock()
    _ = clock.due(timer, reminders: reminders, at: at(950))
    timer.handle(.tick, at: at(1200))
    #expect(clock.due(timer, reminders: reminders, at: at(1210)).isEmpty)
    timer.handle(.tick, at: at(1220))
    #expect(clock.next(timer, reminders: reminders, at: at(1220)) == at(1520))
    #expect(clock.due(timer, reminders: reminders, at: at(1520)) == [.blink])
  }
}

import Foundation
import Testing
@testable import EyeBreakCore

let utc: Calendar = {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(identifier: "UTC")!
  return calendar
}()

func with(_ rules: Rules, warning: Int = 0) -> Settings {
  Settings(focusSeconds: 100, shortBreakSeconds: 10, longBreakSeconds: 50, sessionsPerLongBreak: 3, warningSeconds: warning, rules: rules)
}

extension Rules {
  func with(_ change: (inout Rules) -> Void) -> Rules {
    var copy = self
    change(&copy)
    return copy
  }
}

@Suite struct TimedPause {
  @Test func pauseForEndsOnItsOwnAtTheDeadline() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pauseFor(seconds: 1800), at: at(30))
    #expect(timer.nextDeadline == at(1830))
    timer.handle(.tick, at: at(1829))
    #expect(timer.pauseReasons == [.user])
    timer.handle(.tick, at: at(1830))
    #expect(timer.phase == .focus(due: at(1900), elapsedBefore: 30, since: at(1830)))
    #expect(timer.deadlines.isEmpty)
  }

  @Test func theDeadlineWaitsForOtherReasons() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pauseFor(seconds: 60), at: at(10))
    timer.handle(.pause(.locked), at: at(20))
    timer.handle(.tick, at: at(70))
    #expect(timer.phase == .paused(remaining: 90, elapsed: 10, reasons: [.locked]))
  }

  @Test func resumingByHandDropsTheDeadline() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pauseFor(seconds: 60), at: at(10))
    timer.handle(.resume(.user), at: at(20))
    #expect(timer.deadlines.isEmpty)
    timer.handle(.pause(.user), at: at(30))
    timer.handle(.tick, at: at(500))
    #expect(timer.pauseReasons == [.user])
  }

  @Test func aPlainPauseClearsAnEarlierDeadline() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pauseFor(seconds: 60), at: at(10))
    timer.handle(.pause(.user), at: at(20))
    timer.handle(.tick, at: at(500))
    #expect(timer.pauseReasons == [.user])
  }
}

@Suite struct AutomaticPauses {
  let cool = with(Rules.standard.with { $0.cooldownSeconds = 30 })

  @Test func theLastAutomaticPauseEndsIntoACooldown() {
    var timer = BreakTimer(settings: cool, now: start)
    timer.handle(.pause(.meeting), at: at(10))
    timer.handle(.pause(.video), at: at(20))
    timer.handle(.resume(.meeting), at: at(40))
    #expect(timer.pauseReasons == [.video])
    timer.handle(.resume(.video), at: at(50))
    #expect(timer.pauseReasons == [.cooldown])
    timer.handle(.tick, at: at(79))
    #expect(timer.pauseReasons == [.cooldown])
    timer.handle(.tick, at: at(80))
    #expect(timer.phase == .focus(due: at(170), elapsedBefore: 10, since: at(80)))
  }

  @Test func aUserPauseGetsNoCooldown() {
    var timer = BreakTimer(settings: cool, now: start)
    timer.handle(.pause(.user), at: at(10))
    timer.handle(.resume(.user), at: at(20))
    #expect(timer.phase == .focus(due: at(110), elapsedBefore: 10, since: at(20)))
  }

  @Test func aNewAutomaticPauseCancelsTheCooldown() {
    var timer = BreakTimer(settings: cool, now: start)
    timer.handle(.pause(.game), at: at(10))
    timer.handle(.resume(.game), at: at(20))
    timer.handle(.pause(.calendar), at: at(30))
    #expect(timer.pauseReasons == [.calendar])
    #expect(timer.deadlines.isEmpty)
  }

  @Test func noCooldownWhenItIsOff() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.screenShare), at: at(10))
    timer.handle(.resume(.screenShare), at: at(20))
    #expect(timer.phase == .focus(due: at(110), elapsedBefore: 10, since: at(20)))
  }

  @Test func resumingAReasonThatIsNotThereLeavesTheCooldown() {
    var timer = BreakTimer(settings: cool, now: start)
    timer.handle(.pause(.app), at: at(10))
    timer.handle(.resume(.app), at: at(20))
    let before = timer
    timer.handle(.resume(.app), at: at(25))
    #expect(timer == before)
  }
}

@Suite struct TimeAway {
  @Test func awayAsLongAsTheBreakCountsAsTheBreak() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.returned(awaySeconds: 10), at: at(60))
    #expect(timer.sessionsDone == 1)
    #expect(timer.phase == .focus(due: at(160), elapsedBefore: 0, since: at(60)))
  }

  @Test func aShorterAbsenceChangesNothing() {
    var timer = BreakTimer(settings: quick, now: start)
    let before = timer
    timer.handle(.returned(awaySeconds: 9.5), at: at(60))
    #expect(timer == before)
  }

  @Test func theLongBreakNeedsTheLongAbsence() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    _ = runCycle(&timer, from: 220)
    #expect(timer.upcomingBreak == .long)
    timer.handle(.returned(awaySeconds: 49), at: at(300))
    #expect(timer.sessionsDone == 2)
    timer.handle(.returned(awaySeconds: 50), at: at(301))
    #expect(timer.sessionsDone == 0)
  }

  @Test func awayAsLongAsALongBreakStartsTheCountOver() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    timer.handle(.pause(.locked), at: at(150))
    timer.handle(.returned(awaySeconds: 8 * 3600), at: at(150 + 8 * 3600))
    timer.handle(.resume(.locked), at: at(150 + 8 * 3600))
    #expect(timer.upcomingBreak == .short)
    #expect(timer.sessionsDone == 0)
    #expect(timer.remaining(at: at(150 + 8 * 3600)) == 100)
  }

  @Test func awayShorterThanALongBreakCountsAsOneShortBreak() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    timer.handle(.returned(awaySeconds: 49), at: at(200))
    #expect(timer.sessionsDone == 2)
    #expect(timer.upcomingBreak == .long)
  }

  @Test func aPausedTimerKeepsItsReasonsAndGetsAFullSession() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(70))
    timer.handle(.returned(awaySeconds: 40), at: at(700))
    #expect(timer.phase == .paused(remaining: 100, elapsed: 0, reasons: [.user]))
    #expect(timer.sessionsDone == 1)
  }

  @Test func offMeansAwayNeverCounts() {
    var timer = BreakTimer(settings: with(Rules.standard.with { $0.awayCountsAsBreak = false }), now: start)
    let before = timer
    timer.handle(.returned(awaySeconds: 3600), at: at(60))
    #expect(timer == before)
  }
}

@Suite struct Holding {
  @Test func focusCountsDownWhileHeldAndTheDueBreakWaits() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(40))
    #expect(timer.remaining(at: at(90)) == 10)
    timer.handle(.tick, at: at(100))
    timer.handle(.tick, at: at(4000))
    #expect(timer.isWaiting(at: at(4000)))
    #expect(Readout.title(timer, at: at(4000)) == "Due")
    #expect(Readout.nextRedraw(timer, after: at(4000)) == nil)
  }

  @Test func theBreakStartsFiveSecondsAfterTheRelease() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(40))
    timer.handle(.release, at: at(130))
    #expect(Readout.nextRedraw(timer, after: at(130)) == at(135))
    timer.handle(.tick, at: at(134.9))
    #expect(timer.isWaiting(at: at(134.9)))
    timer.handle(.tick, at: at(135))
    #expect(timer.phase == .onBreak(.short, started: at(135), ends: at(145)))
  }

  @Test func aNewHoldInsideTheGraceStartsTheWaitOver() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(40))
    timer.handle(.release, at: at(130))
    timer.handle(.hold, at: at(134))
    timer.handle(.tick, at: at(135))
    #expect(timer.isWaiting(at: at(135)))
    timer.handle(.release, at: at(140))
    timer.handle(.release, at: at(143))
    timer.handle(.tick, at: at(145))
    #expect(timer.phase == .onBreak(.short, started: at(145), ends: at(155)))
  }

  @Test func aHoldThatEndsWellBeforeTheBreakDelaysNothing() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(40))
    timer.handle(.release, at: at(50))
    timer.handle(.tick, at: at(100))
    #expect(timer.phase == .onBreak(.short, started: at(100), ends: at(110)))
  }

  @Test func typingHoldsOnlyADueBreakAndOnlyForAMinute() {
    let timer = BreakTimer(settings: quick, now: start)
    #expect(!timer.waitsForTyping(keyIdle: 0, at: at(99)))
    #expect(timer.waitsForTyping(keyIdle: 0, breakTime: true, at: at(50)))
    #expect(timer.waitsForTyping(keyIdle: 1.9, at: at(100)))
    #expect(!timer.waitsForTyping(keyIdle: 2, at: at(100)))
    #expect(timer.waitsForTyping(keyIdle: 0, at: at(159)))
    #expect(!timer.waitsForTyping(keyIdle: 0, at: at(160)))
  }

  @Test func theHoldOutlivesAPause() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(40))
    timer.handle(.pause(.user), at: at(50))
    timer.handle(.resume(.user), at: at(60))
    timer.handle(.tick, at: at(110))
    #expect(timer.isWaiting(at: at(110)))
  }

  @Test func aBreakTheyAskForStartsAtOnceAndAScheduledOneWaits() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.hold, at: at(10))
    timer.handle(.scheduledBreak, at: at(20))
    #expect(timer.isWaiting(at: at(20)))
    timer.handle(.startBreak, at: at(25))
    #expect(timer.phase == .onBreak(.short, started: at(25), ends: at(35)))
  }
}

@Suite struct FirmBreaks {
  @Test func skipWaitsForItsDelay() {
    var timer = BreakTimer(settings: with(Rules.standard.with { $0.skip = .after(seconds: 5) }), now: start)
    timer.handle(.tick, at: at(100))
    #expect(timer.skipAvailableAt == at(105))
    timer.handle(.skipBreak, at: at(104))
    #expect(timer.phase == .onBreak(.short, started: at(100), ends: at(110)))
    timer.handle(.skipBreak, at: at(105))
    #expect(timer.phase == .focus(due: at(205), elapsedBefore: 0, since: at(105)))
  }

  @Test func anUnskippableBreakRunsItsLength() {
    var timer = BreakTimer(settings: with(Rules.standard.with { $0.skip = .never }), now: start)
    timer.handle(.startBreak, at: at(10))
    timer.handle(.skipBreak, at: at(19))
    #expect(timer.skipAvailableAt == nil)
    #expect(timer.phase == .onBreak(.short, started: at(10), ends: at(20)))
  }

  @Test func postponesStopAtTheSessionLimitAndComeBackNextSession() {
    var timer = BreakTimer(settings: with(Rules.standard.with { $0.postponesPerSession = 2 }), now: start)
    for t in [10.0, 20, 30] { timer.handle(.postpone(seconds: 60), at: at(t)) }
    #expect(timer.remaining(at: start) == 220)
    #expect(!timer.canPostpone(at: at(30)))
    _ = runCycle(&timer, from: 30)
    #expect(timer.canPostpone(at: at(400)))
  }

  @Test func theDailyLimitHoldsAcrossSessionsUntilTheNextDay() {
    let noon = utc.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 12))!
    var timer = BreakTimer(settings: with(Rules.standard.with { $0.postponesPerDay = 2 }), now: noon, calendar: utc)
    timer.handle(.postpone(seconds: 60), at: noon)
    timer.handle(.startBreak, at: noon.addingTimeInterval(1))
    timer.handle(.skipBreak, at: noon.addingTimeInterval(2))
    timer.handle(.postpone(seconds: 60), at: noon.addingTimeInterval(3))
    #expect(!timer.canPostpone(at: noon.addingTimeInterval(4)))
    let lateEvening = noon.addingTimeInterval(11 * 3600 + 59 * 60)
    #expect(!timer.canPostpone(at: lateEvening))
    #expect(timer.canPostpone(at: noon.addingTimeInterval(12 * 3600)))
  }
}

@Suite struct Warning {
  @Test func theWarningCoversOnlyItsLastSeconds() {
    let timer = BreakTimer(settings: with(.standard, warning: 10), now: start)
    #expect(timer.warning(at: at(89)) == nil)
    #expect(timer.warning(at: at(90)) == 10)
    #expect(timer.warning(at: at(99.5)) == 0.5)
    #expect(BreakTimer(settings: quick, now: start).warning(at: at(95)) == nil)
  }

  @Test func aPausedTimerShowsNoWarning() {
    var timer = BreakTimer(settings: with(.standard, warning: 10), now: start)
    timer.handle(.pause(.user), at: at(95))
    #expect(timer.warning(at: at(95)) == nil)
  }
}

@Suite struct ScheduledBreaks {
  @Test func aScheduledBreakStartsOnlyDuringFocus() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(10))
    timer.handle(.scheduledBreak, at: at(20))
    #expect(timer.pauseReasons == [.user])
    timer.handle(.resume(.user), at: at(30))
    timer.handle(.scheduledBreak, at: at(40))
    #expect(timer.phase == .onBreak(.short, started: at(40), ends: at(50)))
  }

  @Test func theNextTimeIsTodayOrTomorrow() {
    let morning = utc.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 10, minute: 30))!
    let times = [15 * 60, 9 * 60]
    #expect(DailyTimes.next(after: morning, minutes: times, calendar: utc) == utc.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 15)))
    let evening = morning.addingTimeInterval(8 * 3600)
    #expect(DailyTimes.next(after: evening, minutes: times, calendar: utc) == utc.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 9)))
    #expect(DailyTimes.next(after: morning, minutes: [], calendar: utc) == nil)
  }
}

@Suite struct WorkingHours {
  let hours = WorkHours.weekdaysNineToFive
  func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  @Test func insideAndOutside() {
    #expect(hours.isWorking(at: date(11, 9), calendar: utc))
    #expect(hours.isWorking(at: date(11, 16, 59), calendar: utc))
    #expect(!hours.isWorking(at: date(11, 17), calendar: utc))
    #expect(!hours.isWorking(at: date(11, 8, 59), calendar: utc))
    #expect(!hours.isWorking(at: date(12, 10), calendar: utc))
  }

  @Test func theNextChangeSkipsTheWeekend() {
    #expect(hours.nextChange(after: date(11, 10), calendar: utc) == date(11, 17))
    #expect(hours.nextChange(after: date(11, 17), calendar: utc) == date(14, 9))
    #expect(hours.nextChange(after: date(13, 23), calendar: utc) == date(14, 9))
  }
}

@Suite struct PausedReminders {
  let blink = [Reminder(kind: .blink, everySeconds: 300)]

  @Test func remindersKeepTheirIntervalWhilePaused() {
    var timer = BreakTimer(now: start)
    var clock = NudgeClock()
    timer.handle(.pause(.user), at: at(100))
    #expect(clock.due(timer, reminders: blink, whilePaused: true, at: at(100)) == [])
    #expect(clock.next(timer, reminders: blink, whilePaused: true, at: at(100)) == at(400))
    #expect(clock.due(timer, reminders: blink, whilePaused: true, at: at(399)) == [])
    #expect(clock.due(timer, reminders: blink, whilePaused: true, at: at(400)) == [.blink])
    #expect(clock.due(timer, reminders: blink, whilePaused: true, at: at(401)) == [])
    #expect(clock.next(timer, reminders: blink, whilePaused: true, at: at(401)) == at(700))
  }

  @Test func offOrLockedMeansNoReminders() {
    var timer = BreakTimer(now: start)
    var clock = NudgeClock()
    timer.handle(.pause(.user), at: at(100))
    _ = clock.due(timer, reminders: blink, at: at(100))
    #expect(clock.due(timer, reminders: blink, at: at(1000)) == [])
    #expect(clock.next(timer, reminders: blink, at: at(1000)) == nil)
    timer.handle(.pause(.locked), at: at(1000))
    #expect(clock.due(timer, reminders: blink, whilePaused: true, at: at(2000)) == [])
    #expect(clock.next(timer, reminders: blink, whilePaused: true, at: at(2000)) == nil)
  }
}

@Suite struct ScriptedControl {
  @Test func aLongBreakOnDemandResetsTheCount() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    timer.handle(.startLongBreak, at: at(120))
    #expect(timer.phase == .onBreak(.long, started: at(120), ends: at(170)))
    timer.handle(.tick, at: at(170))
    #expect(timer.sessionsDone == 0)
  }

  @Test func restartGivesAFullSessionAndKeepsTheCountAndThePause() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    timer.handle(.restart, at: at(150))
    #expect(timer.phase == .focus(due: at(250), elapsedBefore: 0, since: at(150)))
    #expect(timer.sessionsDone == 1)
    timer.handle(.pauseFor(seconds: 60), at: at(160))
    timer.handle(.restart, at: at(170))
    #expect(timer.phase == .paused(remaining: 100, elapsed: 0, reasons: [.user]))
    #expect(timer.nextDeadline == at(220))
  }

  @Test func restartDuringABreakEndsItUncounted() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.startBreak, at: at(10))
    timer.handle(.restart, at: at(12))
    #expect(timer.phase == .focus(due: at(112), elapsedBefore: 0, since: at(12)))
    #expect(timer.sessionsDone == 0)
  }
}

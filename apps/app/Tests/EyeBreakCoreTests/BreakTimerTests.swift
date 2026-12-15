import Foundation
import Testing
@testable import EyeBreakCore

let start = Date(timeIntervalSinceReferenceDate: 0)
func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

let quick = Settings(focusSeconds: 100, shortBreakSeconds: 10, longBreakSeconds: 50, sessionsPerLongBreak: 3)

func runCycle(_ timer: inout BreakTimer, from t: TimeInterval) -> TimeInterval {
  let breakStart = t + timer.remaining(at: at(t))
  timer.handle(.tick, at: at(breakStart))
  let breakEnd = breakStart + timer.remaining(at: at(breakStart))
  timer.handle(.tick, at: at(breakEnd))
  return breakEnd
}

@Suite struct Cycle {
  @Test func defaultsAreTheTwentyTwentyTwentyRule() {
    let timer = BreakTimer(now: start)
    #expect(timer.settings == Settings(focusSeconds: 1200, shortBreakSeconds: 20, longBreakSeconds: 300, sessionsPerLongBreak: 3))
    #expect(timer.remaining(at: start) == 1200)
    #expect(timer.upcomingBreak == .short)
  }

  @Test func focusTurnsIntoABreakWhenDue() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.tick, at: at(99))
    #expect(timer.phase == .focus(due: at(100), elapsedBefore: 0, since: start))
    timer.handle(.tick, at: at(100))
    #expect(timer.phase == .onBreak(.short, started: at(100), ends: at(110)))
  }

  @Test func aBreakEndsIntoAFreshFocusSession() {
    var timer = BreakTimer(settings: quick, now: start)
    let end = runCycle(&timer, from: 0)
    #expect(end == 110)
    #expect(timer.phase == .focus(due: at(210), elapsedBefore: 0, since: at(110)))
    #expect(timer.sessionsDone == 1)
  }

  @Test func everyThirdBreakIsLongThenTheCountStartsOver() {
    var timer = BreakTimer(settings: quick, now: start)
    var t: TimeInterval = 0
    var kinds: [BreakKind] = []
    for _ in 0..<6 {
      kinds.append(timer.upcomingBreak)
      t = runCycle(&timer, from: t)
    }
    #expect(kinds == [.short, .short, .long, .short, .short, .long])
  }

  @Test func aLateTickStartsTheBreakAtThatTick() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.tick, at: at(500))
    #expect(timer.phase == .onBreak(.short, started: at(500), ends: at(510)))
  }
}

@Suite struct Bypass {
  @Test func skipEndsTheBreakAndCountsTheSession() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.tick, at: at(100))
    timer.handle(.skipBreak, at: at(103))
    #expect(timer.phase == .focus(due: at(203), elapsedBefore: 0, since: at(103)))
    #expect(timer.sessionsDone == 1)
  }

  @Test func skipOutsideABreakDoesNothing() {
    var timer = BreakTimer(settings: quick, now: start)
    let before = timer
    timer.handle(.skipBreak, at: at(5))
    #expect(timer == before)
  }

  @Test func postponePushesTheBreakBackAndKeepsFocusTime() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.postpone(seconds: 60), at: at(90))
    #expect(timer.remaining(at: at(90)) == 70)
    #expect(timer.focusElapsed(at: at(90)) == 90)
    timer.handle(.tick, at: at(100))
    #expect(timer.upcomingBreak == .short)
    #expect(timer.phase == .focus(due: at(160), elapsedBefore: 0, since: start))
  }

  @Test func postponeDuringABreakDoesNothing() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.startBreak, at: at(10))
    let before = timer
    timer.handle(.postpone(seconds: 60), at: at(12))
    #expect(timer == before)
  }

  @Test func startBreakNowStartsTheUpcomingBreak() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.startBreak, at: at(30))
    #expect(timer.phase == .onBreak(.short, started: at(30), ends: at(40)))
    timer.handle(.startBreak, at: at(35))
    #expect(timer.phase == .onBreak(.short, started: at(30), ends: at(40)))
  }
}

@Suite struct Pausing {
  @Test func pauseFreezesTheCountdownAndResumeContinuesIt() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(30))
    #expect(timer.remaining(at: at(1000)) == 70)
    #expect(timer.focusElapsed(at: at(1000)) == 30)
    timer.handle(.tick, at: at(1000))
    #expect(timer.phase == .paused(remaining: 70, elapsed: 30, reasons: [.user]))
    timer.handle(.resume(.user), at: at(1000))
    #expect(timer.phase == .focus(due: at(1070), elapsedBefore: 30, since: at(1000)))
    #expect(timer.focusElapsed(at: at(1010)) == 40)
  }

  @Test func theTimerRunsOnlyWhenEveryReasonIsGone() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(10))
    timer.handle(.pause(.locked), at: at(20))
    timer.handle(.resume(.user), at: at(30))
    #expect(timer.phase == .paused(remaining: 90, elapsed: 10, reasons: [.locked]))
    timer.handle(.resume(.locked), at: at(40))
    #expect(timer.phase == .focus(due: at(130), elapsedBefore: 10, since: at(40)))
  }

  @Test func waking_doesNotUndoAUserPause() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(10))
    timer.handle(.pause(.asleep), at: at(20))
    timer.handle(.resume(.asleep), at: at(5000))
    #expect(timer.phase == .paused(remaining: 90, elapsed: 10, reasons: [.user]))
  }

  @Test func lockingDuringABreakCountsTheBreakAndPausesTheNextSession() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.tick, at: at(100))
    timer.handle(.pause(.locked), at: at(104))
    #expect(timer.sessionsDone == 1)
    #expect(timer.phase == .paused(remaining: 100, elapsed: 0, reasons: [.locked]))
  }

  @Test func resumingWithoutAPauseDoesNothing() {
    var timer = BreakTimer(settings: quick, now: start)
    let before = timer
    timer.handle(.resume(.asleep), at: at(10))
    #expect(timer == before)
  }

  @Test func postponeWhilePausedAddsToTheFrozenTime() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.pause(.user), at: at(30))
    timer.handle(.postpone(seconds: 300), at: at(40))
    #expect(timer.remaining(at: at(40)) == 370)
  }
}

@Suite struct ChangingSettings {
  @Test func aShorterFocusKeepsTheTimeAlreadySpent() {
    var timer = BreakTimer(settings: quick, now: start)
    var shorter = quick
    shorter.focusSeconds = 50
    timer.handle(.updateSettings(shorter), at: at(30))
    #expect(timer.remaining(at: at(30)) == 20)
    timer.handle(.updateSettings(shorter), at: at(60))
    #expect(timer.remaining(at: at(60)) == 0)
  }

  @Test func fewerSessionsMakeTheNextBreakLong() {
    var timer = BreakTimer(settings: quick, now: start)
    _ = runCycle(&timer, from: 0)
    var two = quick
    two.sessionsPerLongBreak = 2
    timer.handle(.updateSettings(two), at: at(120))
    #expect(timer.upcomingBreak == .long)
  }

  @Test func aRunningBreakKeepsItsLength() {
    var timer = BreakTimer(settings: quick, now: start)
    timer.handle(.startBreak, at: at(0))
    var longer = quick
    longer.shortBreakSeconds = 99
    timer.handle(.updateSettings(longer), at: at(1))
    #expect(timer.phase == .onBreak(.short, started: start, ends: at(10)))
  }
}

import Foundation
import Testing
@testable import EyeBreakCore

@Suite struct Title {
  @Test(arguments: [
    (1200.0, "20m"), (111.0, "2m"), (61.0, "2m"), (60.5, "2m"), (60.0, "60s"), (59.2, "60s"), (5.0, "5s"), (0.0, "0s"),
  ])
  func roundsUpToMinutesAboveSixtySeconds(remaining: TimeInterval, expected: String) {
    let settings = Settings(focusSeconds: 1200, shortBreakSeconds: 20, longBreakSeconds: 300, sessionsPerLongBreak: 3)
    let timer = BreakTimer(settings: settings, now: start)
    #expect(Readout.title(timer, at: at(1200 - remaining)) == expected)
  }

  @Test func showsPausedWhilePaused() {
    var timer = BreakTimer(now: start)
    timer.handle(.pause(.user), at: start)
    #expect(Readout.title(timer, at: start) == "Paused")
  }
}

@Suite struct Redraw {
  @Test func minutesRedrawOncePerMinuteOnTheMinute() {
    let timer = BreakTimer(now: start)
    #expect(Readout.nextRedraw(timer, after: start) == at(60))
    #expect(Readout.nextRedraw(timer, after: at(30.5)) == at(60))
    #expect(Readout.nextRedraw(timer, after: at(1080)) == at(1140))
  }

  @Test func theLastMinuteRedrawsEverySecond() {
    let timer = BreakTimer(now: start)
    #expect(Readout.nextRedraw(timer, after: at(1140)) == at(1141))
    #expect(Readout.nextRedraw(timer, after: at(1150.25)) == at(1151))
    #expect(Readout.nextRedraw(timer, after: at(1199)) == at(1200))
  }

  @Test func everyTitleChangeLandsOnARedraw() {
    let timer = BreakTimer(now: start)
    var now = start
    var titles = [Readout.title(timer, at: now)]
    var redraws = 0
    while let next = Readout.nextRedraw(timer, after: now), next <= at(1200), redraws < 200 {
      now = next
      titles.append(Readout.title(timer, at: now))
      redraws += 1
    }
    #expect(redraws == 79)
    #expect(Set(titles).count == titles.count)
    #expect(titles.prefix(3) == ["20m", "19m", "18m"])
    #expect(titles.suffix(2) == ["1s", "0s"])
  }

  @Test func aBreakRedrawsEverySecond() {
    var timer = BreakTimer(now: start)
    timer.handle(.startBreak, at: start)
    #expect(Readout.nextRedraw(timer, after: at(0.4)) == at(1))
  }

  @Test func aPausedTimerNeverRedraws() {
    var timer = BreakTimer(now: start)
    timer.handle(.pause(.locked), at: start)
    #expect(Readout.nextRedraw(timer, after: start) == nil)
  }
}

@Suite struct Words {
  @Test(arguments: [(111.0, "01:51"), (0.2, "00:01"), (3723.0, "1:02:03"), (1200.0, "20:00")])
  func clock(interval: TimeInterval, expected: String) {
    #expect(Readout.clock(interval) == expected)
  }

  @Test(arguments: [(1, "1 sec"), (20, "20 secs"), (60, "1 min"), (300, "5 mins"), (1140, "19 mins")])
  func length(seconds: Int, expected: String) {
    #expect(Readout.length(seconds: seconds) == expected)
  }
}

import Foundation
import Testing
import EyeBreakCore
@testable import EyeBreak

@MainActor
@Suite struct ReminderSettingsTests {
  let defaults: UserDefaults
  let name = "eyebreak.tests.\(UUID().uuidString)"

  init() throws {
    defaults = try #require(UserDefaults(suiteName: name))
  }

  private func finish() { defaults.removePersistentDomain(forName: name) }

  @Test func defaultsAreOnAndSpreadApart() {
    defer { finish() }
    let blink = ReminderStore.load(.blink, from: defaults)
    let posture = ReminderStore.load(.posture, from: defaults)
    #expect(blink == ReminderConfig(enabled: true, everySeconds: 300, size: .medium, position: .topCenter, sound: .none))
    #expect(posture == ReminderConfig(enabled: true, everySeconds: 600, size: .medium, position: .bottomCenter, sound: .none))
  }

  @Test func savedValuesRoundTrip() {
    defer { finish() }
    let config = ReminderConfig(enabled: false, everySeconds: 120, size: .large, position: .middleRight, sound: .tink)
    ReminderStore.save(config, for: .posture, to: defaults)
    #expect(ReminderStore.load(.posture, from: defaults) == config)
    #expect(ReminderStore.load(.blink, from: defaults).enabled)
  }

  @Test func badValuesFallBackAndSecondsClamp() {
    defer { finish() }
    defaults.set("huge", forKey: "blinkSize")
    defaults.set("nowhere", forKey: "blinkPosition")
    defaults.set("glass", forKey: "blinkSound")
    defaults.set(-5, forKey: "blinkSeconds")
    defaults.set(10_000_000, forKey: "postureSeconds")
    #expect(ReminderStore.load(.blink, from: defaults) == ReminderKind.blink.defaults)
    #expect(ReminderStore.load(.posture, from: defaults).everySeconds == ReminderStore.secondsRange.upperBound)
  }

  @Test func shortSecondsFromLaunchArgumentsAreKept() {
    defer { finish() }
    defaults.set(3, forKey: "blinkSeconds")
    #expect(ReminderStore.load(.blink, from: defaults).everySeconds == 3)
  }

  @Test func onlyEnabledKindsReachTheCore() {
    defer { finish() }
    ReminderStore.save(ReminderConfig(enabled: false, everySeconds: 60, size: .small, position: .topLeft, sound: .none), for: .blink, to: defaults)
    let reminders = ReminderStore.reminders(ReminderStore.loadAll(from: defaults))
    #expect(reminders == [Reminder(kind: .posture, everySeconds: 600)])
  }

  @Test func soundsAreOnlyPopTinkAndMorse() {
    let names = Set(ReminderSound.allCases.compactMap(\.systemName))
    #expect(names == ["Pop", "Tink", "Morse"])
    #expect(ReminderSound.none.systemName == nil)
  }
}

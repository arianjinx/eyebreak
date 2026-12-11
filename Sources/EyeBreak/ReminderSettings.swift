import Foundation
import AppKit
import EyeBreakCore

enum ReminderSize: String, CaseIterable {
  case small, medium, large

  var width: CGFloat {
    switch self {
    case .small: 220
    case .medium: 280
    case .large: 340
    }
  }

  var height: CGFloat {
    switch self {
    case .small: 84
    case .medium: 100
    case .large: 120
    }
  }

  var title: String { rawValue.capitalized }
}

/// One cell of the 3x3 grid a card can sit in.
enum GridCell: String, CaseIterable {
  case topLeft, topCenter, topRight
  case middleLeft, middleCenter, middleRight
  case bottomLeft, bottomCenter, bottomRight

  /// 0 is the left column.
  var column: Int { GridCell.allCases.firstIndex(of: self)! % 3 }
  /// 0 is the top row.
  var row: Int { GridCell.allCases.firstIndex(of: self)! / 3 }

  var title: String {
    let rows = ["Top", "Middle", "Bottom"]
    let columns = ["left", "center", "right"]
    return "\(rows[row]) \(columns[column])"
  }
}

/// Plain clicks and pops only. Never add a musical or chime tone.
enum ReminderSound: String, CaseIterable {
  case none, pop, tink, morse

  var systemName: String? {
    switch self {
    case .none: nil
    case .pop: "Pop"
    case .tink: "Tink"
    case .morse: "Morse"
    }
  }

  var title: String { rawValue.capitalized }

  func play() {
    guard let systemName else { return }
    NSSound(named: NSSound.Name(systemName))?.play()
  }
}

struct ReminderConfig: Equatable {
  var enabled: Bool
  var everySeconds: Int
  var size: ReminderSize
  var position: GridCell
  var sound: ReminderSound
}

extension ReminderKind {
  var key: String {
    switch self {
    case .blink: "blink"
    case .posture: "posture"
    }
  }

  var defaults: ReminderConfig {
    switch self {
    case .blink: ReminderConfig(enabled: true, everySeconds: 300, size: .medium, position: .topCenter, sound: .none)
    case .posture: ReminderConfig(enabled: true, everySeconds: 600, size: .medium, position: .bottomCenter, sound: .none)
    }
  }
}

/// Reminder settings in UserDefaults. Launch arguments such as `-blinkEnabled NO` win through the argument domain.
enum ReminderStore {
  static let secondsRange = 1...7200

  static func registerDefaults(_ defaults: UserDefaults = .standard) {
    var values: [String: Any] = [:]
    for kind in ReminderKind.allCases {
      let config = kind.defaults
      values[key(kind, "Enabled")] = config.enabled
      values[key(kind, "Seconds")] = config.everySeconds
      values[key(kind, "Size")] = config.size.rawValue
      values[key(kind, "Position")] = config.position.rawValue
      values[key(kind, "Sound")] = config.sound.rawValue
    }
    defaults.register(defaults: values)
  }

  static func load(_ kind: ReminderKind, from defaults: UserDefaults = .standard) -> ReminderConfig {
    registerDefaults(defaults)
    let fallback = kind.defaults
    let seconds = defaults.integer(forKey: key(kind, "Seconds"))
    return ReminderConfig(
      enabled: defaults.bool(forKey: key(kind, "Enabled")),
      everySeconds: seconds > 0 ? min(seconds, secondsRange.upperBound) : fallback.everySeconds,
      size: ReminderSize(rawValue: defaults.string(forKey: key(kind, "Size")) ?? "") ?? fallback.size,
      position: GridCell(rawValue: defaults.string(forKey: key(kind, "Position")) ?? "") ?? fallback.position,
      sound: ReminderSound(rawValue: defaults.string(forKey: key(kind, "Sound")) ?? "") ?? fallback.sound)
  }

  static func loadAll(from defaults: UserDefaults = .standard) -> [ReminderKind: ReminderConfig] {
    Dictionary(uniqueKeysWithValues: ReminderKind.allCases.map { ($0, load($0, from: defaults)) })
  }

  static func save(_ config: ReminderConfig, for kind: ReminderKind, to defaults: UserDefaults = .standard) {
    defaults.set(config.enabled, forKey: key(kind, "Enabled"))
    defaults.set(config.everySeconds, forKey: key(kind, "Seconds"))
    defaults.set(config.size.rawValue, forKey: key(kind, "Size"))
    defaults.set(config.position.rawValue, forKey: key(kind, "Position"))
    defaults.set(config.sound.rawValue, forKey: key(kind, "Sound"))
  }

  /// What the core plans with: only the enabled kinds.
  static func reminders(_ configs: [ReminderKind: ReminderConfig]) -> [Reminder] {
    ReminderKind.allCases.compactMap { kind in
      configs[kind].flatMap { $0.enabled ? Reminder(kind: kind, everySeconds: $0.everySeconds) : nil }
    }
  }

  private static func key(_ kind: ReminderKind, _ name: String) -> String { kind.key + name }
}

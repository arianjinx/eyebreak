import Foundation
import EyeBreakCore

/// Settings in UserDefaults, as seconds. Launch arguments such as `-focusSeconds 5` win through the argument domain.
enum SettingsStore {
  private static let focusKey = "focusSeconds"
  private static let breakKey = "breakSeconds"
  private static let longBreakKey = "longBreakSeconds"
  private static let sessionsKey = "sessionsPerLongBreak"

  static func load(_ defaults: UserDefaults = .standard) -> Settings {
    let standard = Settings.standard
    return Settings(
      focusSeconds: positive(defaults, focusKey, standard.focusSeconds),
      shortBreakSeconds: positive(defaults, breakKey, standard.shortBreakSeconds),
      longBreakSeconds: positive(defaults, longBreakKey, standard.longBreakSeconds),
      sessionsPerLongBreak: positive(defaults, sessionsKey, standard.sessionsPerLongBreak)
    )
  }

  static func save(_ settings: Settings, to defaults: UserDefaults = .standard) {
    defaults.set(settings.focusSeconds, forKey: focusKey)
    defaults.set(settings.shortBreakSeconds, forKey: breakKey)
    defaults.set(settings.longBreakSeconds, forKey: longBreakKey)
    defaults.set(settings.sessionsPerLongBreak, forKey: sessionsKey)
  }

  private static func positive(_ defaults: UserDefaults, _ key: String, _ fallback: Int) -> Int {
    let value = defaults.integer(forKey: key)
    return value > 0 ? value : fallback
  }
}

/// Clears every setting the app saved in its own defaults, so each one falls back to its default.
/// The menu bar spot stays, and so does the login item's first-run flag: without it the next launch would
/// add EyeBreak to Login Items again, even for someone who turned that off.
enum SettingsReset {
  static func isKept(_ key: String) -> Bool { key.hasPrefix("NSStatusItem ") || key == "loginItemConfigured" }

  static func clear(_ defaults: UserDefaults = .standard, domain: String = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName) {
    for key in (defaults.persistentDomain(forName: domain) ?? [:]).keys where !isKept(key) {
      defaults.removeObject(forKey: key)
    }
  }
}

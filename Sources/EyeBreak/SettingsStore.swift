import Foundation
import EyeBreakCore
import ServiceManagement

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

enum LoginItem {
  private static let doneKey = "loginItemConfigured"

  /// Adds the packaged app to Login Items once. Runs from `swift run` do nothing.
  static func registerOnFirstRun(_ defaults: UserDefaults = .standard) {
    guard Bundle.main.bundleIdentifier == "app.eyebreak", !defaults.bool(forKey: doneKey) else { return }
    do {
      try SMAppService.mainApp.register()
      defaults.set(true, forKey: doneKey)
    } catch {
      FileHandle.standardError.write(Data("eyebreak: login item: \(error)\n".utf8))
    }
  }
}

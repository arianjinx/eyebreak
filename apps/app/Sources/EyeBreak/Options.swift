import Foundation
import EyeBreakCore

enum EscapeAction: String, CaseIterable {
  case skip, lock, nothing

  var title: String {
    switch self {
    case .skip: "Skip the break"
    case .lock: "Lock the screen"
    case .nothing: "Nothing"
    }
  }
}

enum SkipChoice: String, CaseIterable {
  case anytime, after, never

  var title: String {
    switch self {
    case .anytime: "Any time"
    case .after: "After a short wait"
    case .never: "Never"
    }
  }
}

/// A break start or end sound: plain clicks and pops only, or the person's own file.
enum BreakSound: String, CaseIterable {
  case none, pop, tink, morse, file

  var title: String { self == .file ? "Your own file…" : rawValue.capitalized }
}

/// Every shell setting beside the four timer lengths, flat so each one is a UserDefaults key and a launch argument.
struct Options: Equatable {
  var warningSeconds = 0
  var skip = SkipChoice.anytime
  var skipAfterSeconds = 10
  var postponesPerSession = 0
  var postponesPerDay = 0
  var awayCountsAsBreak = true
  var blockQuitDuringBreak = false
  var escapeAction = EscapeAction.skip
  var lockButton = true
  var breakTimes: [Int] = []

  var waitForMicrophone = true
  var waitIgnoredApps: [String] = []
  var waitForTyping = true
  var pauseForMeetings = false
  var ignoredMicrophones: [String] = []
  var pauseForVideo = false
  var videoIgnoredApps: [String] = []
  var pauseForScreenShare = false
  var pauseForGames = false
  var pauseApps: [String] = []
  var pauseForCalendar = false
  var calendars: [String] = []
  var cooldownSeconds = 0
  var alertOnAutoPause = false
  var workHoursEnabled = false
  var workDays: [Int] = [2, 3, 4, 5, 6]
  var workStartMinute = 9 * 60
  var workEndMinute = 17 * 60

  var breakStartShortcut = ""
  var breakEndShortcut = ""
  var breakImagePath = ""
  var shortBreakMessage = ""
  var longBreakMessage = ""
  var breakStartSound = BreakSound.none
  var breakEndSound = BreakSound.none
  var breakStartSoundPath = ""
  var breakEndSoundPath = ""
  var notifyBreakStart = false
  var notifyBreakEnd = false
  var nudgeWhenWorkingOnBreak = false

  var dimDuringReminders = false
  var remindersOnAllScreens = false
  var remindersWhilePaused = false

  var globalShortcuts = false
  var popover = false

  var rules: Rules {
    let rule: SkipRule = switch skip {
    case .anytime: .anytime
    case .after: .after(seconds: skipAfterSeconds)
    case .never: .never
    }
    return Rules(
      skip: rule,
      postponesPerSession: postponesPerSession > 0 ? postponesPerSession : nil,
      postponesPerDay: postponesPerDay > 0 ? postponesPerDay : nil,
      awayCountsAsBreak: awayCountsAsBreak,
      cooldownSeconds: cooldownSeconds)
  }

  var workHours: WorkHours? {
    guard workHoursEnabled, workStartMinute < workEndMinute else { return nil }
    return WorkHours(weekdays: Set(workDays.filter((1...7).contains)), startMinute: workStartMinute, endMinute: workEndMinute)
  }

  /// The timer settings with these options folded in.
  func applied(to settings: Settings) -> Settings {
    var settings = settings
    settings.warningSeconds = min(max(warningSeconds, 0), 60)
    settings.rules = rules
    return settings
  }
}

/// One UserDefaults key and the Options field it holds.
enum OptionField {
  case bool(WritableKeyPath<Options, Bool>)
  case int(WritableKeyPath<Options, Int>, ClosedRange<Int>)
  case string(WritableKeyPath<Options, String>)
  case strings(WritableKeyPath<Options, [String]>)
  case ints(WritableKeyPath<Options, [Int]>)
  case escape(WritableKeyPath<Options, EscapeAction>)
  case skip(WritableKeyPath<Options, SkipChoice>)
  case sound(WritableKeyPath<Options, BreakSound>)
}

/// Options in UserDefaults. Launch arguments such as `-pauseForMeetings YES` win through the argument domain.
enum OptionsStore {
  static let fields: [(key: String, field: OptionField)] = [
    ("warningSeconds", .int(\.warningSeconds, 0...60)),
    ("skipRule", .skip(\.skip)),
    ("skipAfterSeconds", .int(\.skipAfterSeconds, 1...300)),
    ("postponesPerSession", .int(\.postponesPerSession, 0...20)),
    ("postponesPerDay", .int(\.postponesPerDay, 0...100)),
    ("awayCountsAsBreak", .bool(\.awayCountsAsBreak)),
    ("blockQuitDuringBreak", .bool(\.blockQuitDuringBreak)),
    ("escapeAction", .escape(\.escapeAction)),
    ("lockButton", .bool(\.lockButton)),
    ("breakTimes", .ints(\.breakTimes)),
    ("waitForMicrophone", .bool(\.waitForMicrophone)),
    ("waitIgnoredApps", .strings(\.waitIgnoredApps)),
    ("waitForTyping", .bool(\.waitForTyping)),
    ("pauseForMeetings", .bool(\.pauseForMeetings)),
    ("ignoredMicrophones", .strings(\.ignoredMicrophones)),
    ("pauseForVideo", .bool(\.pauseForVideo)),
    ("videoIgnoredApps", .strings(\.videoIgnoredApps)),
    ("pauseForScreenShare", .bool(\.pauseForScreenShare)),
    ("pauseForGames", .bool(\.pauseForGames)),
    ("pauseApps", .strings(\.pauseApps)),
    ("pauseForCalendar", .bool(\.pauseForCalendar)),
    ("calendars", .strings(\.calendars)),
    ("cooldownSeconds", .int(\.cooldownSeconds, 0...600)),
    ("alertOnAutoPause", .bool(\.alertOnAutoPause)),
    ("workHoursEnabled", .bool(\.workHoursEnabled)),
    ("workDays", .ints(\.workDays)),
    ("workStartMinute", .int(\.workStartMinute, 0...1439)),
    ("workEndMinute", .int(\.workEndMinute, 1...1440)),
    ("breakStartShortcut", .string(\.breakStartShortcut)),
    ("breakEndShortcut", .string(\.breakEndShortcut)),
    ("breakImagePath", .string(\.breakImagePath)),
    ("shortBreakMessage", .string(\.shortBreakMessage)),
    ("longBreakMessage", .string(\.longBreakMessage)),
    ("breakStartSound", .sound(\.breakStartSound)),
    ("breakEndSound", .sound(\.breakEndSound)),
    ("breakStartSoundPath", .string(\.breakStartSoundPath)),
    ("breakEndSoundPath", .string(\.breakEndSoundPath)),
    ("notifyBreakStart", .bool(\.notifyBreakStart)),
    ("notifyBreakEnd", .bool(\.notifyBreakEnd)),
    ("nudgeWhenWorkingOnBreak", .bool(\.nudgeWhenWorkingOnBreak)),
    ("dimDuringReminders", .bool(\.dimDuringReminders)),
    ("remindersOnAllScreens", .bool(\.remindersOnAllScreens)),
    ("remindersWhilePaused", .bool(\.remindersWhilePaused)),
    ("globalShortcuts", .bool(\.globalShortcuts)),
    ("popover", .bool(\.popover)),
  ]

  static func load(_ defaults: UserDefaults = .standard) -> Options {
    var options = Options()
    for (key, field) in fields where defaults.object(forKey: key) != nil {
      switch field {
      case .bool(let path): options[keyPath: path] = defaults.bool(forKey: key)
      case .int(let path, let range): options[keyPath: path] = min(max(defaults.integer(forKey: key), range.lowerBound), range.upperBound)
      case .string(let path): options[keyPath: path] = defaults.string(forKey: key) ?? ""
      case .strings(let path): options[keyPath: path] = list(defaults.object(forKey: key)).map { $0 }
      case .ints(let path): options[keyPath: path] = list(defaults.object(forKey: key)).compactMap { Int($0) }
      case .escape(let path): options[keyPath: path] = EscapeAction(rawValue: defaults.string(forKey: key) ?? "") ?? options[keyPath: path]
      case .skip(let path): options[keyPath: path] = SkipChoice(rawValue: defaults.string(forKey: key) ?? "") ?? options[keyPath: path]
      case .sound(let path): options[keyPath: path] = BreakSound(rawValue: defaults.string(forKey: key) ?? "") ?? options[keyPath: path]
      }
    }
    return options
  }

  static func save(_ options: Options, to defaults: UserDefaults = .standard) {
    for (key, field) in fields {
      switch field {
      case .bool(let path): defaults.set(options[keyPath: path], forKey: key)
      case .int(let path, _): defaults.set(options[keyPath: path], forKey: key)
      case .string(let path): defaults.set(options[keyPath: path], forKey: key)
      case .strings(let path): defaults.set(options[keyPath: path], forKey: key)
      case .ints(let path): defaults.set(options[keyPath: path], forKey: key)
      case .escape(let path): defaults.set(options[keyPath: path].rawValue, forKey: key)
      case .skip(let path): defaults.set(options[keyPath: path].rawValue, forKey: key)
      case .sound(let path): defaults.set(options[keyPath: path].rawValue, forKey: key)
      }
    }
  }

  /// A saved array, or a comma-separated launch argument such as `-pauseApps com.a,com.b`.
  private static func list(_ value: Any?) -> [String] {
    if let array = value as? [Any] { return array.map { "\($0)" } }
    guard let text = value as? String else { return [] }
    return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }
}

import AppKit
import EyeBreakCore

/// One control in a Settings tab, bound to one Options field.
enum OptionRow {
  case toggle(String, WritableKeyPath<Options, Bool>)
  case number(String, unit: String, WritableKeyPath<Options, Int>, ClosedRange<Int>)
  case text(String, placeholder: String, WritableKeyPath<Options, String>)
  case list(String, placeholder: String, WritableKeyPath<Options, [String]>)
  case clockTimes(String, WritableKeyPath<Options, [Int]>)
  case weekdays(String, WritableKeyPath<Options, [Int]>)
  case minuteOfDay(String, WritableKeyPath<Options, Int>)
  case escape(String, WritableKeyPath<Options, EscapeAction>)
  case skip(String, WritableKeyPath<Options, SkipChoice>)
  case sound(String, WritableKeyPath<Options, BreakSound>)
  case note(String)

  var title: String {
    switch self {
    case .toggle(let t, _), .number(let t, _, _, _), .text(let t, _, _), .list(let t, _, _), .clockTimes(let t, _), .weekdays(let t, _),
         .minuteOfDay(let t, _), .escape(let t, _), .skip(let t, _), .sound(let t, _), .note(let t): t
    }
  }
}

/// The tabs beside Timer and Reminders, each a list of rows.
enum OptionTabs {
  static let pausing: [OptionRow] = [
    .toggle("Pause during calls and meetings (a microphone in use)", \.pauseForMeetings),
    .list("Microphones that do not count", placeholder: "names, comma-separated", \.ignoredMicrophones),
    .toggle("Pause while a video plays", \.pauseForVideo),
    .list("Apps whose video does not count", placeholder: "bundle ids, comma-separated", \.videoIgnoredApps),
    .toggle("Pause while the screen is recorded or shared", \.pauseForScreenShare),
    .toggle("Pause while a game is in front", \.pauseForGames),
    .list("Pause while one of these apps is in front", placeholder: "bundle ids, comma-separated", \.pauseApps),
    .toggle("Pause during calendar events", \.pauseForCalendar),
    .list("Calendars", placeholder: "names, comma-separated; empty is all", \.calendars),
    .note("To pause for a Focus, add EyeBreak's Pause Breaks filter in System Settings › Focus."),
    .number("Cooldown after an automatic pause", unit: "seconds", \.cooldownSeconds, 0...600),
    .toggle("Alert with a sound when an automatic pause starts", \.alertOnAutoPause),
    .toggle("Run only in working hours", \.workHoursEnabled),
    .weekdays("Working days (1 is Sunday)", \.workDays),
    .minuteOfDay("Working hours start", \.workStartMinute),
    .minuteOfDay("Working hours end", \.workEndMinute),
  ]

  static let breaks: [OptionRow] = [
    .number("Warning before a break", unit: "seconds", \.warningSeconds, 0...60),
    .toggle("Time away from the Mac counts as a break", \.awayCountsAsBreak),
    .clockTimes("Also break at these times (HH:MM)", \.breakTimes),
    .skip("Skip", \.skip),
    .number("Skip wait", unit: "seconds", \.skipAfterSeconds, 1...300),
    .number("Postpones per session (0 is no limit)", unit: "times", \.postponesPerSession, 0...20),
    .number("Postpones per day (0 is no limit)", unit: "times", \.postponesPerDay, 0...100),
    .toggle("No Quit during a break", \.blockQuitDuringBreak),
    .escape("Esc pressed twice", \.escapeAction),
    .toggle("Lock screen button on the break screen", \.lockButton),
    .text("Break screen image", placeholder: "path to an image", \.breakImagePath),
    .text("Short break message", placeholder: "Look at something 20 feet away.", \.shortBreakMessage),
    .text("Long break message", placeholder: "Stand up and stretch.", \.longBreakMessage),
    .sound("Sound when a break starts", \.breakStartSound),
    .text("Start sound file", placeholder: "path to a sound", \.breakStartSoundPath),
    .sound("Sound when a break ends", \.breakEndSound),
    .text("End sound file", placeholder: "path to a sound", \.breakEndSoundPath),
    .toggle("Notify when a break starts", \.notifyBreakStart),
    .toggle("Notify when a break ends", \.notifyBreakEnd),
    .toggle("Nudge when you keep working on a break", \.nudgeWhenWorkingOnBreak),
    .text("Shortcut to run when a break starts", placeholder: "Shortcut name", \.breakStartShortcut),
    .text("Shortcut to run when a break ends", placeholder: "Shortcut name", \.breakEndShortcut),
  ]

  static let control: [OptionRow] = [
    .toggle("Dim the screen a little behind reminders", \.dimDuringReminders),
    .toggle("Show reminders on every screen", \.remindersOnAllScreens),
    .toggle("Keep showing reminders while paused", \.remindersWhilePaused),
    .toggle("Global shortcuts", \.globalShortcuts),
    .note("⌃⌥⌘B starts a break, ⌃⌥⌘P pauses or resumes, ⌃⌥⌘N postpones 5 minutes, ⌃⌥⌘S skips."),
    .toggle("Show a popover with a large countdown instead of the menu", \.popover),
  ]
}

/// A Settings tab built from rows. Every change goes straight to the host.
final class OptionsPane: NSObject, NSTextFieldDelegate {
  private unowned let host: TimerHost
  let rows: [OptionRow]
  let view: NSView
  private var controls: [NSView] = []

  init(rows: [OptionRow], host: TimerHost) {
    self.rows = rows
    self.host = host
    let grid = NSGridView()
    view = grid
    super.init()
    grid.rowSpacing = 8
    grid.columnSpacing = 12
    for (index, row) in rows.enumerated() {
      let control = makeControl(row, tag: index)
      controls.append(control)
      if case .note = row {
        grid.addRow(with: [NSGridCell.emptyContentView, control])
      } else if case .toggle = row {
        grid.addRow(with: [NSGridCell.emptyContentView, control])
      } else {
        grid.addRow(with: [NSTextField(labelWithString: row.title), control])
      }
    }
    grid.column(at: 0).xPlacement = .trailing
    grid.rowAlignment = .firstBaseline
  }

  /// The control for a row, for tests.
  func control(titled title: String) -> NSView? {
    rows.firstIndex { $0.title == title }.map { controls[$0] }
  }

  private func makeControl(_ row: OptionRow, tag: Int) -> NSView {
    let options = host.options
    switch row {
    case .toggle(let title, let path):
      let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(changed(_:)))
      box.state = options[keyPath: path] ? .on : .off
      box.tag = tag
      return box
    case .number(_, let unit, let path, let range):
      let field = NSTextField(string: "\(options[keyPath: path])")
      field.alignment = .right
      field.widthAnchor.constraint(equalToConstant: 60).isActive = true
      field.formatter = { let f = NumberFormatter(); f.minimum = range.lowerBound as NSNumber; f.maximum = range.upperBound as NSNumber; f.allowsFloats = false; return f }()
      field.tag = tag
      field.target = self
      field.action = #selector(changed(_:))
      return NSStackView(views: [field, NSTextField(labelWithString: unit)])
    case .text(_, let placeholder, let path):
      return textField(options[keyPath: path], placeholder, tag)
    case .list(_, let placeholder, let path):
      return textField(options[keyPath: path].joined(separator: ", "), placeholder, tag)
    case .clockTimes(_, let path):
      return textField(options[keyPath: path].map(Self.clock).joined(separator: ", "), "12:30, 15:00", tag)
    case .weekdays(_, let path):
      return textField(options[keyPath: path].map(String.init).joined(separator: ", "), "2, 3, 4, 5, 6", tag)
    case .minuteOfDay(_, let path):
      return textField(Self.clock(options[keyPath: path]), "09:00", tag)
    case .escape(_, let path):
      return popup(EscapeAction.allCases.map(\.title), EscapeAction.allCases.firstIndex(of: options[keyPath: path]) ?? 0, tag)
    case .skip(_, let path):
      return popup(SkipChoice.allCases.map(\.title), SkipChoice.allCases.firstIndex(of: options[keyPath: path]) ?? 0, tag)
    case .sound(_, let path):
      return popup(BreakSound.allCases.map(\.title), BreakSound.allCases.firstIndex(of: options[keyPath: path]) ?? 0, tag)
    case .note(let text):
      let label = NSTextField(wrappingLabelWithString: text)
      label.textColor = .secondaryLabelColor
      label.font = .systemFont(ofSize: 11)
      label.preferredMaxLayoutWidth = 380
      return label
    }
  }

  private func textField(_ value: String, _ placeholder: String, _ tag: Int) -> NSTextField {
    let field = NSTextField(string: value)
    field.placeholderString = placeholder
    field.widthAnchor.constraint(equalToConstant: 240).isActive = true
    field.tag = tag
    field.target = self
    field.action = #selector(changed(_:))
    field.delegate = self
    return field
  }

  private func popup(_ titles: [String], _ selected: Int, _ tag: Int) -> NSPopUpButton {
    let button = NSPopUpButton()
    button.addItems(withTitles: titles)
    button.selectItem(at: selected)
    button.tag = tag
    button.target = self
    button.action = #selector(changed(_:))
    return button
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    if let field = notification.object as? NSControl { changed(field) }
  }

  @objc func changed(_ sender: NSControl) {
    guard rows.indices.contains(sender.tag) else { return }
    var options = host.options
    switch rows[sender.tag] {
    case .toggle(_, let path): options[keyPath: path] = (sender as? NSButton)?.state == .on
    case .number(_, _, let path, let range): options[keyPath: path] = min(max(sender.integerValue, range.lowerBound), range.upperBound)
    case .text(_, _, let path): options[keyPath: path] = sender.stringValue.trimmingCharacters(in: .whitespaces)
    case .list(_, _, let path): options[keyPath: path] = Self.items(sender.stringValue)
    case .clockTimes(_, let path): options[keyPath: path] = Self.items(sender.stringValue).compactMap(Self.minute).filter { $0 < 1440 }
    case .weekdays(_, let path): options[keyPath: path] = Self.items(sender.stringValue).compactMap { Int($0) }.filter((1...7).contains)
    case .minuteOfDay(_, let path):
      guard let minute = Self.minute(sender.stringValue) else { return }
      options[keyPath: path] = minute
    case .escape(_, let path): options[keyPath: path] = EscapeAction.allCases[(sender as? NSPopUpButton)?.indexOfSelectedItem ?? 0]
    case .skip(_, let path): options[keyPath: path] = SkipChoice.allCases[(sender as? NSPopUpButton)?.indexOfSelectedItem ?? 0]
    case .sound(_, let path): options[keyPath: path] = BreakSound.allCases[(sender as? NSPopUpButton)?.indexOfSelectedItem ?? 0]
    case .note: return
    }
    if options != host.options { host.update(options) }
  }

  static func items(_ text: String) -> [String] {
    text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
  }

  /// "9:05" or "09:05" as minutes after midnight; "24:00" is the end of the day.
  static func minute(_ text: String) -> Int? {
    let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
    guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]), (0...59).contains(minute) else { return nil }
    let total = hour * 60 + minute
    return (0...1440).contains(total) ? total : nil
  }

  static func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
}

import AppKit
import EventKit
import EyeBreakCore
import UniformTypeIdentifiers
@preconcurrency import UserNotifications

/// A grant a setting needs. When it is missing, the pane says so in place, with a button to the System Settings pane.
enum Access {
  case calendars, notifications

  var missing: String {
    switch self {
    case .calendars: "EyeBreak cannot read your calendars."
    case .notifications: "Notifications for EyeBreak are off."
    }
  }

  var pane: URL {
    switch self {
    case .calendars: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!
    case .notifications: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(Bundle.main.bundleIdentifier ?? "")")!
    }
  }

  func wanted(_ options: Options) -> Bool {
    switch self {
    case .calendars: options.pauseForCalendar
    case .notifications: options.notifyBreakStart || options.notifyBreakEnd
    }
  }

  /// Answers whether the person turned the grant off. A grant not asked for yet is not denied.
  static var denied: (Access, @escaping @MainActor @Sendable (Bool) -> Void) -> Void = { access, done in
    switch access {
    case .calendars:
      done([.denied, .restricted, .writeOnly].contains(EKEventStore.authorizationStatus(for: .event)))
    case .notifications:
      guard Signature.isPackaged else { return done(false) }
      UNUserNotificationCenter.current().getNotificationSettings { settings in
        let off = settings.authorizationStatus == .denied
        Task { @MainActor in done(off) }
      }
    }
  }
}

/// Where a token field's suggestions come from.
enum TokenChoices {
  case none, microphones, calendars

  var all: [String] {
    switch self {
    case .none: []
    case .microphones: Microphones.devices().map(\.name)
    case .calendars:
      EKEventStore.authorizationStatus(for: .event) == .fullAccess ? EKEventStore().calendars(for: .event).map(\.title) : []
    }
  }
}

/// One control in a Settings pane, bound to Options fields.
indirect enum OptionRow {
  /// A checkbox, with a secondary line under its title when its effect is not plain from the title.
  case toggle(String, WritableKeyPath<Options, Bool>, detail: String? = nil)
  case number(String, unit: String, WritableKeyPath<Options, Int>, ClosedRange<Int>, zero: String? = nil)
  case text(String, placeholder: String, WritableKeyPath<Options, String>)
  case tokens(String, placeholder: String, WritableKeyPath<Options, [String]>, TokenChoices)
  case apps(String, WritableKeyPath<Options, [String]>)
  case clockTimes(String, WritableKeyPath<Options, [Int]>)
  case weekdays(String, WritableKeyPath<Options, [Int]>)
  case hours(String, start: WritableKeyPath<Options, Int>, end: WritableKeyPath<Options, Int>)
  case image(String, WritableKeyPath<Options, String>)
  case escape(String, WritableKeyPath<Options, EscapeAction>)
  case skip(String, WritableKeyPath<Options, SkipChoice>, wait: WritableKeyPath<Options, Int>)
  case sound(String, WritableKeyPath<Options, BreakSound>, file: WritableKeyPath<Options, String>)
  case view(String, NSView)
  case note(String)
  case section(String)
  /// The missing-grant line and its button, shown only while the setting wants the grant and it is denied.
  case access(Access)
  /// A row that only matters while a checkbox is on: indented under it, and disabled while it is off.
  case under(WritableKeyPath<Options, Bool>, OptionRow)

  var title: String {
    switch self {
    case .toggle(let t, _, _), .number(let t, _, _, _, _), .text(let t, _, _), .tokens(let t, _, _, _), .apps(let t, _), .clockTimes(let t, _),
         .weekdays(let t, _), .hours(let t, _, _), .image(let t, _), .escape(let t, _), .skip(let t, _, _), .sound(let t, _, _),
         .view(let t, _), .note(let t), .section(let t): t
    case .access(let access): access.missing
    case .under(_, let row): row.title
    }
  }
}

/// The panes beside General's timer rows, each a list of rows in titled groups.
enum OptionTabs {
  static let general: [OptionRow] = [
    .section("Before a break"),
    .number("Warn", unit: "seconds", \.warningSeconds, 0...60),
    .clockTimes("Also break at", \.breakTimes),
    .toggle("Time away from the Mac counts as a break", \.awayCountsAsBreak, detail: "When you are away at least as long as the next break. After 3 minutes with no input, the timer waits for you."),
    .section("Menu bar"),
    .toggle("Show a large countdown instead of the menu", \.popover, detail: "Right-click the menu bar icon for the menu."),
    .section("Keyboard"),
    .toggle(
      "Global shortcuts", \.globalShortcuts,
      detail: "⌃⌥⌘B starts a break, ⌃⌥⌘P pauses or resumes, ⌃⌥⌘N postpones 5 minutes, ⌃⌥⌘S skips."),
  ]

  static let breaks: [OptionRow] = [
    .section("Skipping and postponing"),
    .skip("Allow skipping", \.skip, wait: \.skipAfterSeconds),
    .number("Postpones per session", unit: "times", \.postponesPerSession, 0...20, zero: "No limit"),
    .number("Postpones per day", unit: "times", \.postponesPerDay, 0...100, zero: "No limit"),
    .escape("Pressing Esc twice", \.escapeAction),
    .toggle("Prevent quitting during a break", \.blockQuitDuringBreak),
    .section("Break screen"),
    .text("Short break message", placeholder: "Look at something 20 feet away.", \.shortBreakMessage),
    .text("Long break message", placeholder: "Stand up and stretch.", \.longBreakMessage),
    .image("Background image", \.breakImagePath),
    .toggle("Show a Lock Screen button", \.lockButton),
    .toggle("Remind me when I keep working on a break", \.nudgeWhenWorkingOnBreak),
  ]

  static let reminders: [OptionRow] = [
    .section("All reminders"),
    .toggle("Dim the screen a little behind reminders", \.dimDuringReminders),
    .toggle("Show reminders on every screen", \.remindersOnAllScreens),
    .toggle("Keep showing reminders while paused", \.remindersWhilePaused),
  ]

  static let notifications: [OptionRow] = [
    .section("Sounds"),
    .sound("Break starts", \.breakStartSound, file: \.breakStartSoundPath),
    .sound("Break ends", \.breakEndSound, file: \.breakEndSoundPath),
    .section("Notifications"),
    .toggle("Notify when a break starts", \.notifyBreakStart),
    .toggle("Notify when a break ends", \.notifyBreakEnd),
    .access(.notifications),
    .section("Shortcuts app"),
    .text("Run when a break starts", placeholder: "Shortcut name", \.breakStartShortcut),
    .text("Run when a break ends", placeholder: "Shortcut name", \.breakEndShortcut),
  ]

  static let pausing: [OptionRow] = [
    .section("Hold a due break"),
    .toggle("While the microphone is in use", \.waitForMicrophone, detail: "The timer keeps counting. The break starts once the microphone has been off for 5 seconds."),
    .under(\.waitForMicrophone, .apps("Except by", \.waitIgnoredApps)),
    .toggle("While I am typing", \.waitForTyping, detail: "For up to a minute."),
    .section("Pause automatically"),
    .toggle("During calls", \.pauseForMeetings, detail: "While any microphone is in use."),
    .under(\.pauseForMeetings, .tokens("Except", placeholder: "Microphone names", \.ignoredMicrophones, .microphones)),
    .toggle("While a video plays", \.pauseForVideo),
    .under(\.pauseForVideo, .apps("Except in", \.videoIgnoredApps)),
    .toggle("While the screen is recorded or shared", \.pauseForScreenShare),
    .toggle("While a game is in front", \.pauseForGames),
    .toggle("During calendar events", \.pauseForCalendar),
    .under(\.pauseForCalendar, .tokens("Calendars", placeholder: "All calendars", \.calendars, .calendars)),
    .access(.calendars),
    .apps("While using", \.pauseApps),
    .note("To pause for a Focus, add EyeBreak's Pause Breaks filter in System Settings › Focus."),
    .section("After an automatic pause"),
    .number("Cooldown", unit: "seconds", \.cooldownSeconds, 0...600),
    .note("The timer stays paused this long once the reason is gone."),
    .toggle("Play a sound when an automatic pause starts", \.alertOnAutoPause, detail: "Also sends a notification."),
    .section("Working hours"),
    .toggle("Pause outside working hours", \.workHoursEnabled),
    .under(\.workHoursEnabled, .weekdays("Days", \.workDays)),
    .under(\.workHoursEnabled, .hours("Hours", start: \.workStartMinute, end: \.workEndMinute)),
  ]
}

/// A Settings pane built from rows: a bold heading over each group, with every group's labels in one column.
/// Every change goes straight to the host.
final class OptionsPane: NSObject, NSTokenFieldDelegate, NSPathControlDelegate {
  static let indent: CGFloat = 20

  private unowned let host: TimerHost
  let rows: [OptionRow]
  let view: NSView
  /// The grids whose first column holds labels, so Settings can give every pane the same label column.
  private(set) var grids: [NSGridView] = []
  private var controls: [NSView] = []
  private var readers: [Int: (inout Options) -> Void] = [:]
  private var dependents: [(WritableKeyPath<Options, Bool>, NSView)] = []
  private var choices: [Int: TokenChoices] = [:]
  private var appFields: Set<Int> = []
  private var refreshers: [() -> Void] = []
  private var accessRows: [(Access, NSGridRow)] = []
  /// Called when a row appears or goes, so Settings can fit the window again.
  var onResize: () -> Void = {}
  /// Width constraints of the fields made for the row being built, so an indented field can end where the others do.
  private var fieldWidths: [NSLayoutConstraint] = []
  static let fieldWidth: CGFloat = 260

  init(rows: [OptionRow], host: TimerHost) {
    self.rows = rows
    self.host = host
    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    view = stack
    super.init()
    var nested: NSGridView?
    var indented: [(NSGridView, [NSLayoutConstraint])] = []
    for (index, row) in rows.enumerated() {
      fieldWidths = []
      let control = makeControl(row.inner, tag: index)
      controls.append(control)
      control.setAccessibilityLabel(row.title)
      if case .section = row {
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(20, after: last) }
        stack.addArrangedSubview(control)
        nested = nil
        continue
      }
      if grids.isEmpty || stack.arrangedSubviews.last !== grids.last {
        let grid = Self.grid()
        grids.append(grid)
        stack.addArrangedSubview(grid)
      }
      let grid = grids[grids.count - 1]
      if case .under(let parent, let inner) = row {
        dependents.append((parent, control))
        if nested == nil {
          let inside = Self.grid()
          let holder = Self.inset(inside, NSEdgeInsets(top: 0, left: Self.indent, bottom: 0, right: 0))
          grid.addRow(with: [NSGridCell.emptyContentView, holder])
          nested = inside
        }
        if let nested { indented.append((nested, fieldWidths)) }
        if inner.hasLabel {
          let label = Self.label(inner.title)
          dependents.append((parent, label))
          nested?.addRow(with: [label, control])
        } else {
          nested?.addRow(with: [NSGridCell.emptyContentView, control])
        }
        if let nested { track(inner, nested) }
        continue
      }
      nested = nil
      grid.addRow(with: row.hasLabel ? [Self.label(row.title), control] : [NSGridCell.emptyContentView, Self.withDetail(row, control)])
      track(row, grid)
    }
    alignColumns(indented)
    refreshDependents()
    refreshAccess()
  }

  private func alignColumns(_ indented: [(NSGridView, [NSLayoutConstraint])]) {
    for grid in grids {
      grid.column(at: 0).xPlacement = .trailing
    }
    for (grid, widths) in indented {
      grid.column(at: 0).width = Self.labelWidth(grid)
      let inset = Self.indent + Self.labelWidth(grid) + grid.columnSpacing
      for width in widths { width.constant = Self.fieldWidth - inset }
    }
  }

  /// Remembers a missing-grant row, hidden until `refreshAccess` finds the grant denied.
  private func track(_ row: OptionRow, _ grid: NSGridView) {
    guard case .access(let access) = row else { return }
    let added = grid.row(at: grid.numberOfRows - 1)
    added.isHidden = true
    accessRows.append((access, added))
  }

  /// A checkbox with its secondary line right under its title, or the control alone.
  private static func withDetail(_ row: OptionRow, _ control: NSView) -> NSView {
    guard case .toggle(_, _, let detail?) = row else { return control }
    let stack = NSStackView(views: [control, underTitle(secondary(detail))])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 2
    return stack
  }

  private static func underTitle(_ view: NSView) -> NSView {
    inset(view, NSEdgeInsets(top: 0, left: checkboxTitleInset, bottom: 0, right: 0))
  }

  /// How far a checkbox's title sits from its left edge, so a secondary line starts under the title.
  static let checkboxTitleInset: CGFloat = {
    let box = NSButton(checkboxWithTitle: "x", target: nil, action: nil)
    return box.cell?.titleRect(forBounds: NSRect(origin: .zero, size: box.fittingSize)).minX ?? 20
  }()

  static func secondary(_ text: String) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.textColor = .secondaryLabelColor
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    label.preferredMaxLayoutWidth = 300
    return label
  }

  /// Shows each missing-grant row while its setting is on and the grant is denied.
  func refreshAccess() {
    for (access, row) in accessRows {
      guard access.wanted(host.options) else {
        if !row.isHidden { row.isHidden = true; onResize() }
        continue
      }
      Access.denied(access) { [weak self] denied in
        guard row.isHidden == denied else { return }
        row.isHidden = !denied
        self?.onResize()
      }
    }
  }

  @objc private func openPane(_ sender: NSButton) {
    guard case .access(let access) = rows[sender.tag].inner else { return }
    NSWorkspace.shared.open(access.pane)
  }

  /// The widest label in a grid's first column.
  static func labelWidth(_ grid: NSGridView) -> CGFloat {
    (0..<grid.numberOfRows).compactMap { grid.cell(atColumnIndex: 0, rowIndex: $0).contentView?.fittingSize.width }.max() ?? 0
  }

  /// The control for a row, for tests.
  func control(titled title: String) -> NSView? {
    rows.firstIndex { $0.title == title }.map { controls[$0] }
  }

  /// A view that holds `view` with fixed margins. Its fitting size counts the whole of `view`, which a stack view's does not.
  static func inset(_ view: NSView, _ margins: NSEdgeInsets) -> NSView {
    let holder = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    holder.addSubview(view)
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: margins.left),
      view.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -margins.right),
      view.topAnchor.constraint(equalTo: holder.topAnchor, constant: margins.top),
      view.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -margins.bottom),
    ])
    return holder
  }

  private static func grid() -> NSGridView {
    let grid = NSGridView()
    grid.rowSpacing = 8
    grid.columnSpacing = 8
    grid.rowAlignment = .firstBaseline
    return grid
  }

  private static func label(_ title: String) -> NSTextField { NSTextField(labelWithString: "\(title):") }

  private func makeControl(_ row: OptionRow, tag: Int) -> NSView {
    let options = host.options
    switch row {
    case .toggle(let title, let path, _):
      let box = NSButton(checkboxWithTitle: title, target: self, action: #selector(changed(_:)))
      box.state = options[keyPath: path] ? .on : .off
      box.tag = tag
      readers[tag] = { $0[keyPath: path] = box.state == .on }
      return box
    case .number(_, let unit, let path, let range, let zero):
      let (stack, value) = number(options[keyPath: path], range: range, unit: unit, zero: zero, tag: tag)
      readers[tag] = { $0[keyPath: path] = value() }
      return stack
    case .text(_, let placeholder, let path):
      let field = textField(options[keyPath: path], placeholder, tag)
      readers[tag] = { $0[keyPath: path] = field.stringValue.trimmingCharacters(in: .whitespaces) }
      return field
    case .tokens(_, let placeholder, let path, let source):
      let field = tokenField(options[keyPath: path], placeholder, tag)
      choices[tag] = source
      readers[tag] = { $0[keyPath: path] = Self.tokens(field) }
      return field
    case .apps(_, let path):
      return appsControl(options, path, tag)
    case .clockTimes(_, let path):
      return clockTimesControl(options, path, tag)
    case .weekdays(_, let path):
      return weekdaysControl(options, path, tag)
    case .hours(_, let start, let end):
      return hoursControl(options, start, end, tag)
    case .image(_, let path):
      return imageControl(options, path, tag)
    case .escape(_, let path):
      let button = popup(EscapeAction.allCases.map(\.title), EscapeAction.allCases.firstIndex(of: options[keyPath: path]) ?? 0, tag)
      readers[tag] = { $0[keyPath: path] = EscapeAction.allCases[button.indexOfSelectedItem] }
      return button
    case .skip(_, let path, let wait):
      return skipControl(options, path, wait, tag)
    case .sound(_, let path, let file):
      return soundControl(options, path, file, tag)
    case .view(_, let view):
      return view
    case .note(let text):
      return Self.secondary(text)
    case .access(let access):
      return accessControl(access, tag)
    case .section(let text):
      let label = NSTextField(labelWithString: text)
      label.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
      return label
    case .under(_, let inner):
      return makeControl(inner, tag: tag)
    }
  }

  private func appsControl(_ options: Options, _ path: WritableKeyPath<Options, [String]>, _ tag: Int) -> NSView {
    let field = tokenField(options[keyPath: path], "None", tag)
    appFields.insert(tag)
    let add = NSButton(title: "Add App…", target: self, action: #selector(addApp(_:)))
    add.tag = tag
    add.controlSize = .small
    add.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    readers[tag] = { $0[keyPath: path] = Self.tokens(field) }
    let stack = NSStackView(views: [field, add])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 6
    return stack
  }

  private func clockTimesControl(_ options: Options, _ path: WritableKeyPath<Options, [Int]>, _ tag: Int) -> NSView {
    let field = tokenField(options[keyPath: path].map(Self.clock), "12:30, 15:00", tag)
    readers[tag] = { options in
      options[keyPath: path] = Self.tokens(field).compactMap(Self.minute).filter { $0 < 1440 }
      field.objectValue = options[keyPath: path].map(Self.clock)
    }
    return field
  }

  private func weekdaysControl(_ options: Options, _ path: WritableKeyPath<Options, [Int]>, _ tag: Int) -> NSView {
    let calendar = Calendar.current
    let days = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
    let segments = NSSegmentedControl(
      labels: days.map { calendar.veryShortStandaloneWeekdaySymbols[$0 - 1] }, trackingMode: .selectAny, target: self, action: #selector(changed(_:)))
    for index in days.indices { segments.setWidth(24, forSegment: index) }
    for (index, day) in days.enumerated() {
      segments.setSelected(options[keyPath: path].contains(day), forSegment: index)
      segments.setToolTip(calendar.weekdaySymbols[day - 1], forSegment: index)
    }
    segments.tag = tag
    readers[tag] = { $0[keyPath: path] = days.indices.filter(segments.isSelected).map { days[$0] }.sorted() }
    return segments
  }

  private func hoursControl(_ options: Options, _ start: WritableKeyPath<Options, Int>, _ end: WritableKeyPath<Options, Int>, _ tag: Int) -> NSView {
    let from = timePicker(options[keyPath: start], tag)
    let to = timePicker(min(options[keyPath: end], 1439), tag)
    from.setAccessibilityLabel("Start")
    to.setAccessibilityLabel("End")
    readers[tag] = { options in
      options[keyPath: start] = Self.minute(of: from.dateValue)
      options[keyPath: end] = max(1, Self.minute(of: to.dateValue))
    }
    let stack = NSStackView(views: [from, NSTextField(labelWithString: "to"), to])
    stack.spacing = 6
    return stack
  }

  private func imageControl(_ options: Options, _ path: WritableKeyPath<Options, String>, _ tag: Int) -> NSView {
    let control = NSPathControl()
    control.pathStyle = .popUp
    control.isEditable = true
    control.allowedTypes = [UTType.image.identifier]
    control.placeholderString = "None"
    control.url = options[keyPath: path].isEmpty ? nil : URL(fileURLWithPath: options[keyPath: path])
    control.delegate = self
    control.tag = tag
    control.target = self
    control.action = #selector(changed(_:))
    readers[tag] = { $0[keyPath: path] = control.url?.path ?? "" }
    return control
  }

  private func skipControl(_ options: Options, _ path: WritableKeyPath<Options, SkipChoice>, _ wait: WritableKeyPath<Options, Int>, _ tag: Int) -> NSView {
    let button = popup(SkipChoice.allCases.map(\.title), SkipChoice.allCases.firstIndex(of: options[keyPath: path]) ?? 0, tag)
    let (seconds, value) = number(options[keyPath: wait], range: 1...300, unit: "seconds", zero: nil, tag: tag)
    seconds.setAccessibilityLabel("Skip wait")
    readers[tag] = { options in
      options[keyPath: path] = SkipChoice.allCases[button.indexOfSelectedItem]
      options[keyPath: wait] = value()
    }
    let refresh = { seconds.isHidden = SkipChoice.allCases[button.indexOfSelectedItem] != .after }
    refreshers.append(refresh)
    refresh()
    let stack = NSStackView(views: [button, seconds])
    stack.spacing = 8
    return stack
  }

  private func soundControl(_ options: Options, _ path: WritableKeyPath<Options, BreakSound>, _ file: WritableKeyPath<Options, String>, _ tag: Int) -> NSView {
    let button = NSPopUpButton()
    button.tag = tag
    button.target = self
    button.action = #selector(soundChosen(_:))
    fillSound(button, options[keyPath: path], options[keyPath: file])
    readers[tag] = { options in
      guard let item = button.selectedItem, let sound = BreakSound(rawValue: item.representedObject as? String ?? "") else { return }
      options[keyPath: path] = sound
      if sound == .file, let chosen = item.toolTip { options[keyPath: file] = chosen }
    }
    return button
  }

  private func accessControl(_ access: Access, _ tag: Int) -> NSView {
    let open = NSButton(title: "Open System Settings", target: self, action: #selector(openPane(_:)))
    open.controlSize = .small
    open.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    open.tag = tag
    let line = NSStackView(views: [Self.secondary(access.missing), open])
    line.orientation = .vertical
    line.alignment = .leading
    line.spacing = 6
    return Self.underTitle(line)
  }

  /// A number field with a stepper and its unit. `zero` names what 0 means, such as "No limit".
  private func number(_ value: Int, range: ClosedRange<Int>, unit: String, zero: String?, tag: Int) -> (NSStackView, () -> Int) {
    let field = NSTextField(string: "")
    let formatter = NumberFormatter()
    formatter.minimum = range.lowerBound as NSNumber
    formatter.maximum = range.upperBound as NSNumber
    formatter.allowsFloats = false
    formatter.zeroSymbol = zero
    field.formatter = formatter
    field.integerValue = value
    field.alignment = .right
    field.widthAnchor.constraint(equalToConstant: zero == nil ? 56 : 76).isActive = true
    field.tag = tag
    field.target = self
    field.action = #selector(changed(_:))
    let stepper = NSStepper()
    stepper.minValue = Double(range.lowerBound)
    stepper.maxValue = Double(range.upperBound)
    stepper.integerValue = value
    stepper.tag = tag
    stepper.target = self
    stepper.action = #selector(stepped(_:))
    steppers[tag] = (stepper, field)
    let stack = NSStackView(views: [field, stepper, NSTextField(labelWithString: unit)])
    stack.spacing = 4
    stack.setCustomSpacing(6, after: stepper)
    let read = { () -> Int in
      let typed = min(max(field.integerValue, range.lowerBound), range.upperBound)
      field.integerValue = typed
      stepper.integerValue = typed
      return typed
    }
    return (stack, read)
  }

  private var steppers: [Int: (NSStepper, NSTextField)] = [:]

  @objc private func stepped(_ sender: NSStepper) {
    guard let (stepper, field) = steppers[sender.tag] else { return }
    field.integerValue = stepper.integerValue
    changed(sender)
  }

  private func textField(_ value: String, _ placeholder: String, _ tag: Int) -> NSTextField {
    let field = NSTextField(string: value)
    field.placeholderString = placeholder
    let width = field.widthAnchor.constraint(equalToConstant: Self.fieldWidth)
    width.isActive = true
    fieldWidths.append(width)
    field.tag = tag
    field.target = self
    field.action = #selector(changed(_:))
    field.delegate = self
    return field
  }

  private func tokenField(_ values: [String], _ placeholder: String, _ tag: Int) -> NSTokenField {
    let field = NSTokenField()
    field.objectValue = values
    field.placeholderString = placeholder
    let width = field.widthAnchor.constraint(equalToConstant: Self.fieldWidth)
    width.isActive = true
    fieldWidths.append(width)
    field.tag = tag
    field.target = self
    field.action = #selector(changed(_:))
    field.delegate = self
    return field
  }

  private func timePicker(_ minute: Int, _ tag: Int) -> NSDatePicker {
    let picker = NSDatePicker()
    picker.datePickerStyle = .textFieldAndStepper
    picker.datePickerElements = .hourMinute
    picker.dateValue = Self.date(minute: minute)
    picker.tag = tag
    picker.target = self
    picker.action = #selector(changed(_:))
    return picker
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

  /// The built-in sounds, the person's own file when one is set, and Choose File… to pick one.
  private func fillSound(_ button: NSPopUpButton, _ sound: BreakSound, _ path: String) {
    button.removeAllItems()
    for choice in BreakSound.allCases where choice != .file {
      button.addItem(withTitle: choice.title)
      button.lastItem?.representedObject = choice.rawValue
    }
    if !path.isEmpty {
      button.menu?.addItem(.separator())
      button.addItem(withTitle: FileManager.default.displayName(atPath: path))
      button.lastItem?.representedObject = BreakSound.file.rawValue
      button.lastItem?.toolTip = path
    }
    button.menu?.addItem(.separator())
    button.addItem(withTitle: "Choose File…")
    let chosen = button.itemArray.firstIndex { $0.representedObject as? String == sound.rawValue } ?? 0
    button.selectItem(at: chosen)
  }

  @objc private func soundChosen(_ sender: NSPopUpButton) {
    guard sender.selectedItem?.representedObject == nil else { return changed(sender) }
    guard case .sound(_, let path, let file) = rows[sender.tag].inner else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio]
    choose(panel) { [weak self] url in
      guard let self else { return }
      var options = self.host.options
      if let url {
        options[keyPath: path] = .file
        options[keyPath: file] = url.path
      }
      self.fillSound(sender, options[keyPath: path], options[keyPath: file])
      if url != nil { self.changed(sender) }
    }
  }

  @objc private func addApp(_ sender: NSButton) {
    guard let field = (sender.superview as? NSStackView)?.arrangedSubviews.first as? NSTokenField else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    choose(panel) { [weak self] _ in
      let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
      guard !ids.isEmpty else { return }
      field.objectValue = Self.tokens(field) + ids.filter { !Self.tokens(field).contains($0) }
      self?.changed(field)
    }
  }

  private func choose(_ panel: NSOpenPanel, then done: @escaping (URL?) -> Void) {
    let finish: (NSApplication.ModalResponse) -> Void = { done($0 == .OK ? panel.url : nil) }
    if let window = view.window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    if let field = notification.object as? NSControl { changed(field) }
  }

  func tokenField(
    _ tokenField: NSTokenField, completionsForSubstring substring: String, indexOfToken tokenIndex: Int,
    indexOfSelectedItem selectedIndex: UnsafeMutablePointer<Int>?
  ) -> [Any]? {
    (choices[tokenField.tag]?.all ?? []).filter { $0.localizedCaseInsensitiveContains(substring) }
  }

  func tokenField(_ tokenField: NSTokenField, displayStringForRepresentedObject representedObject: Any) -> String? {
    guard appFields.contains(tokenField.tag), let id = representedObject as? String,
          let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return representedObject as? String }
    return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
  }

  func pathControl(_ pathControl: NSPathControl, willPopUp menu: NSMenu) {
    guard pathControl.url != nil else { return }
    let clear = NSMenuItem(title: "No Image", action: #selector(clearImage(_:)), keyEquivalent: "")
    clear.target = self
    clear.representedObject = pathControl
    menu.addItem(.separator())
    menu.addItem(clear)
  }

  @objc private func clearImage(_ sender: NSMenuItem) {
    guard let control = sender.representedObject as? NSPathControl else { return }
    control.url = nil
    changed(control)
  }

  @objc func changed(_ sender: NSControl) {
    guard let read = readers[sender.tag] else { return }
    var options = host.options
    read(&options)
    refreshers.forEach { $0() }
    if options != host.options { host.update(options) }
    refreshDependents()
    refreshAccess()
  }

  private func refreshDependents() {
    for (parent, view) in dependents { Self.enable(view, host.options[keyPath: parent]) }
  }

  private static func enable(_ view: NSView, _ on: Bool) {
    if let control = view as? NSControl { control.isEnabled = on }
    view.subviews.forEach { enable($0, on) }
  }

  static func tokens(_ field: NSTokenField) -> [String] {
    ((field.objectValue as? [Any]) ?? []).flatMap { items("\($0)") }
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

  private static let day = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1))!

  static func date(minute: Int) -> Date { Calendar.current.date(byAdding: .minute, value: minute, to: day)! }

  static func minute(of date: Date) -> Int {
    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
    return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
  }
}

private extension OptionRow {
  var inner: OptionRow {
    if case .under(_, let row) = self { return row.inner }
    return self
  }

  var hasLabel: Bool {
    switch inner {
    case .toggle, .note, .access: false
    default: true
    }
  }
}

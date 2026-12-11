import AppKit
import EyeBreakCore

/// One settings line: a text field and a stepper that show a value in the unit the label names.
final class SettingRow: NSObject {
  let label: NSTextField
  let field = NSTextField()
  let stepper = NSStepper()
  let onChange: () -> Void

  init(title: String, unit: String, value: Int, range: ClosedRange<Int>, onChange: @escaping () -> Void) {
    label = NSTextField(labelWithString: "\(title) (\(unit))")
    self.onChange = onChange
    super.init()
    stepper.minValue = Double(range.lowerBound)
    stepper.maxValue = Double(range.upperBound)
    stepper.integerValue = min(max(value, range.lowerBound), range.upperBound)
    stepper.target = self
    stepper.action = #selector(stepped)
    field.integerValue = stepper.integerValue
    field.alignment = .right
    field.target = self
    field.action = #selector(typed)
    field.widthAnchor.constraint(equalToConstant: 60).isActive = true
    field.setAccessibilityLabel(title)
    stepper.setAccessibilityLabel(title)
  }

  var value: Int { stepper.integerValue }

  var views: [NSView] { [label, NSStackView(views: [field, stepper])] }

  @objc private func stepped() {
    field.integerValue = stepper.integerValue
    onChange()
  }

  @objc private func typed() {
    stepper.integerValue = min(max(field.integerValue, Int(stepper.minValue)), Int(stepper.maxValue))
    field.integerValue = stepper.integerValue
    onChange()
  }
}

/// The Settings window. Every change is applied at once through `apply`.
final class SettingsWindowController: NSObject {
  private let window: NSWindow
  private let rows: [SettingRow]
  private let sections: [ReminderSection]
  let panes: [OptionsPane]
  private let apply: (Settings) -> Void

  init(
    settings: Settings, reminders: [ReminderKind: ReminderConfig], host: TimerHost, apply: @escaping (Settings) -> Void,
    applyReminder: @escaping (ReminderKind, ReminderConfig) -> Void,
    preview: @escaping (ReminderKind, ReminderConfig) -> Void
  ) {
    self.apply = apply
    panes = [OptionTabs.breaks, OptionTabs.pausing, OptionTabs.control].map { OptionsPane(rows: $0, host: host) }
    sections = ReminderKind.allCases.map { kind in
      ReminderSection(
        kind: kind, config: reminders[kind] ?? kind.defaults,
        onChange: { applyReminder(kind, $0) }, onPreview: { preview(kind, $0) })
    }
    var notify: () -> Void = {}
    let forward: () -> Void = { notify() }
    rows = [
      SettingRow(title: "Focus", unit: "minutes", value: settings.focusSeconds / 60, range: 1...180, onChange: forward),
      SettingRow(title: "Short break", unit: "seconds", value: settings.shortBreakSeconds, range: 5...600, onChange: forward),
      SettingRow(title: "Long break", unit: "minutes", value: settings.longBreakSeconds / 60, range: 1...60, onChange: forward),
      SettingRow(title: "Long break every N sessions", unit: "sessions", value: settings.sessionsPerLongBreak, range: 1...12, onChange: forward),
    ]
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 360, height: 180),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    super.init()
    notify = { [weak self] in self?.changed() }
    window.title = "EyeBreak Settings"
    window.isReleasedWhenClosed = false
    let grid = NSGridView(views: rows.map(\.views))
    grid.rowSpacing = 12
    grid.columnSpacing = 12
    grid.column(at: 0).xPlacement = .trailing
    let reminderRow = NSStackView(views: sections.map(\.view))
    reminderRow.orientation = .horizontal
    reminderRow.alignment = .top
    reminderRow.spacing = 32
    let timerTab = NSStackView(views: [grid, NSBox.separator(), reminderRow])
    timerTab.orientation = .vertical
    timerTab.alignment = .leading
    timerTab.spacing = 16
    let tabs = NSTabView()
    for (title, view) in [("Timer", timerTab as NSView), ("Breaks", panes[0].view), ("Pausing", panes[1].view), ("Control", panes[2].view)] {
      let item = NSTabViewItem(identifier: title)
      item.label = title
      let holder = NSStackView(views: [view])
      holder.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
      holder.alignment = .top
      item.view = holder
      tabs.addTabViewItem(item)
    }
    let content = NSStackView(views: [tabs, Signature.shared.creditButton()])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 12
    content.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    window.contentView = content
    let fit = [timerTab, panes[0].view, panes[1].view, panes[2].view].map(\.fittingSize)
    tabs.widthAnchor.constraint(equalToConstant: (fit.map(\.width).max() ?? 400) + 60).isActive = true
    tabs.heightAnchor.constraint(equalToConstant: (fit.map(\.height).max() ?? 300) + 80).isActive = true
    window.setContentSize(content.fittingSize)
  }

  var reminderSections: [ReminderSection] { sections }

  func show() {
    window.center()
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
  }

  /// Rows hold units; the core and defaults hold seconds.
  private func changed() {
    apply(Settings(
      focusSeconds: rows[0].value * 60,
      shortBreakSeconds: rows[1].value,
      longBreakSeconds: rows[2].value * 60,
      sessionsPerLongBreak: rows[3].value))
  }
}

private extension NSBox {
  static func separator() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    return box
  }
}

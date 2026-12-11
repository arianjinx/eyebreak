import AppKit
import EyeBreakCore

/// One settings line: a label, then a text field and a stepper with the unit after them.
final class SettingRow: NSObject {
  let label: NSTextField
  let unit: NSTextField
  let field = NSTextField()
  let stepper = NSStepper()
  let onChange: () -> Void

  init(title: String, unit: String, value: Int, range: ClosedRange<Int>, onChange: @escaping () -> Void) {
    label = NSTextField(labelWithString: "\(title):")
    self.unit = NSTextField(labelWithString: unit)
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

  var views: [NSView] { [label, NSStackView(views: [field, stepper, unit])] }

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
/// Each tab sizes the window to its own content, the way a macOS Settings window does.
final class SettingsWindowController: NSObject, NSTabViewDelegate {
  private let window: NSWindow
  private let rows: [SettingRow]
  private let sections: [ReminderSection]
  let panes: [OptionsPane]
  private let apply: (Settings) -> Void
  private let reset: () -> Void
  private let tabs = NSTabView()
  private var tabHeight = NSLayoutConstraint()
  /// How much larger the tab view's constrained size is than the page it shows, measured once it is laid out.
  private var chrome = NSSize.zero

  init(
    settings: Settings, reminders: [ReminderKind: ReminderConfig], host: TimerHost, apply: @escaping (Settings) -> Void,
    applyReminder: @escaping (ReminderKind, ReminderConfig) -> Void,
    preview: @escaping (ReminderKind, ReminderConfig) -> Void,
    reset: @escaping () -> Void
  ) {
    self.apply = apply
    self.reset = reset
    panes = [OptionTabs.breaks, OptionTabs.alerts, OptionTabs.pausing, OptionTabs.control].map { OptionsPane(rows: $0, host: host) }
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
      SettingRow(title: "Long break every", unit: "sessions", value: settings.sessionsPerLongBreak, range: 1...12, onChange: forward),
    ]
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    super.init()
    notify = { [weak self] in self?.changed() }
    window.title = "EyeBreak Settings"
    window.isReleasedWhenClosed = false
    let grid = NSGridView(views: rows.map(\.views))
    grid.rowSpacing = 10
    grid.columnSpacing = 8
    grid.rowAlignment = .firstBaseline
    grid.column(at: 0).xPlacement = .trailing
    let reminderRow = NSStackView(views: sections.map(\.view))
    reminderRow.orientation = .horizontal
    reminderRow.alignment = .top
    reminderRow.distribution = .fillEqually
    reminderRow.spacing = 40
    let separator = NSBox()
    separator.boxType = .separator
    let timerTab = NSStackView(views: [grid, separator, reminderRow])
    timerTab.orientation = .vertical
    timerTab.alignment = .centerX
    timerTab.spacing = 20
    separator.widthAnchor.constraint(equalTo: timerTab.widthAnchor).isActive = true
    let pages: [(String, NSView)] = [
      ("Timer", timerTab), ("Breaks", panes[0].view), ("Alerts", panes[1].view), ("Pausing", panes[2].view), ("Control", panes[3].view),
    ]
    for (title, view) in pages {
      let item = NSTabViewItem(identifier: title)
      item.label = title
      let holder = NSStackView(views: [view])
      holder.orientation = .vertical
      holder.alignment = .centerX
      holder.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
      item.view = holder
      tabs.addTabViewItem(item)
    }
    let resetButton = NSButton(title: "Reset to Defaults…", target: self, action: #selector(confirmReset))
    let content = NSStackView(views: [tabs, resetButton, Signature.shared.creditButton()])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 12
    content.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 16, right: 16)
    window.contentView = content
    let tabWidth = tabs.widthAnchor.constraint(equalToConstant: 600)
    tabHeight = tabs.heightAnchor.constraint(equalToConstant: 600)
    NSLayoutConstraint.activate([tabWidth, tabHeight])
    content.layoutSubtreeIfNeeded()
    if let page = tabs.selectedTabViewItem?.view {
      let laidOut = tabs.alignmentRect(forFrame: tabs.frame).size
      chrome = NSSize(width: laidOut.width - page.frame.width, height: laidOut.height - page.frame.height)
    }
    tabWidth.constant = (tabs.tabViewItems.compactMap { $0.view?.fittingSize.width }.max() ?? 0) + chrome.width
    tabs.delegate = self
    fit(animate: false)
  }

  func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) { fit(animate: window.isVisible) }

  /// Fits the window's height to the chosen tab and keeps its top edge where it was. The width stays the widest tab's.
  private func fit(animate: Bool) {
    guard let page = tabs.selectedTabViewItem?.view, let content = window.contentView else { return }
    tabHeight.constant = page.fittingSize.height + chrome.height
    var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: content.fittingSize))
    frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
    window.setFrame(frame, display: true, animate: animate)
  }

  func close() { window.close() }

  @objc private func confirmReset() {
    let alert = NSAlert()
    alert.messageText = "Reset all EyeBreak settings?"
    alert.informativeText = "Every setting goes back to its default. Your menu bar spot and Start at Login stay as they are."
    alert.addButton(withTitle: "Reset")
    alert.addButton(withTitle: "Cancel")
    alert.buttons[0].hasDestructiveAction = true
    alert.beginSheetModal(for: window) { [weak self] response in
      if response == .alertFirstButtonReturn { self?.reset() }
    }
  }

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

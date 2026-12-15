import AppKit
import EyeBreakCore

/// One timer length: a text field and a stepper with the unit after them.
final class SettingRow: NSObject {
  let title: String
  let unit: NSTextField
  let field = NSTextField()
  let stepper = NSStepper()
  let onChange: () -> Void
  lazy var control: NSStackView = {
    let stack = NSStackView(views: [field, stepper, unit])
    stack.spacing = 4
    stack.setCustomSpacing(6, after: stepper)
    return stack
  }()

  init(title: String, unit: String, value: Int, range: ClosedRange<Int>, onChange: @escaping () -> Void) {
    self.title = title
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
    field.widthAnchor.constraint(equalToConstant: 56).isActive = true
    field.setAccessibilityLabel(title)
    stepper.setAccessibilityLabel(title)
  }

  var value: Int { stepper.integerValue }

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

/// The panes of the Settings window, in toolbar order.
enum SettingsPane: String, CaseIterable {
  case general, breaks, reminders, notifications, pausing

  var title: String { rawValue.capitalized }

  var glyph: Glyph {
    switch self {
    case .general: .gear
    case .breaks: .cup
    case .reminders: .eye
    case .notifications: .bell
    case .pausing: .pauseCircle
    }
  }
}

/// The Settings window: a toolbar of panes, the way a macOS Settings window switches views.
/// Every change is applied at once. Each pane sizes the window to its own content.
final class SettingsWindowController: NSObject, NSTabViewDelegate, NSToolbarDelegate {
  static let paneKey = "settingsPane"

  private let window: NSWindow
  private let rows: [SettingRow]
  private let sections: [ReminderSection]
  let panes: [OptionsPane]
  private let apply: (Settings) -> Void
  private let reset: () -> Void
  private let tabs = NSTabView()
  private let toolbar = NSToolbar(identifier: "EyeBreakSettings")
  private var tabHeight = NSLayoutConstraint()

  init(
    settings: Settings, reminders: [ReminderKind: ReminderConfig], host: TimerHost, apply: @escaping (Settings) -> Void,
    applyReminder: @escaping (ReminderKind, ReminderConfig) -> Void,
    preview: @escaping (ReminderKind, ReminderConfig) -> Void,
    reset: @escaping () -> Void
  ) {
    self.apply = apply
    self.reset = reset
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
    let general: [OptionRow] = [.section("Timer")] + rows.map { .view($0.title, $0.control) } + OptionTabs.general
    panes = [general, OptionTabs.breaks, OptionTabs.reminders, OptionTabs.notifications, OptionTabs.pausing]
      .map { OptionsPane(rows: $0, host: host) }
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 480, height: 300),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    super.init()
    notify = { [weak self] in self?.changed() }
    window.isReleasedWhenClosed = false
    alignLabelColumns()
    addTabs()
    attachToolbar()
    layOutContent()
    tabs.delegate = self
    for pane in panes { pane.onResize = { [weak self] in self?.fit(animate: self?.window.isVisible ?? false) } }
    NotificationCenter.default.addObserver(self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: window)
    let saved = SettingsPane(rawValue: UserDefaults.standard.string(forKey: Self.paneKey) ?? "") ?? .general
    tabs.selectTabViewItem(withIdentifier: saved.rawValue)
    shown(saved, animate: false)
  }

  private func alignLabelColumns() {
    let labelWidth = (panes.flatMap(\.grids) + sections.map(\.grid)).map(OptionsPane.labelWidth).max() ?? 0
    for grid in panes.flatMap(\.grids) + sections.map(\.grid) { grid.column(at: 0).width = labelWidth }
  }

  private static func reminderPage(_ views: [NSView]) -> NSStackView {
    let reminderPage = NSStackView()
    reminderPage.orientation = .vertical
    reminderPage.alignment = .leading
    reminderPage.spacing = 20
    for (index, view) in views.enumerated() {
      if index > 0 {
        let line = NSBox()
        line.boxType = .separator
        reminderPage.addArrangedSubview(line)
        line.widthAnchor.constraint(equalTo: reminderPage.widthAnchor).isActive = true
      }
      reminderPage.addArrangedSubview(view)
      view.widthAnchor.constraint(equalTo: reminderPage.widthAnchor).isActive = true
    }
    return reminderPage
  }

  private func addTabs() {
    let reminderPage = Self.reminderPage(sections.map(\.view) + [panes[2].view])
    let pages: [SettingsPane: NSView] = [
      .general: panes[0].view, .breaks: panes[1].view, .reminders: reminderPage, .notifications: panes[3].view, .pausing: panes[4].view,
    ]
    tabs.tabViewType = .noTabsNoBorder
    for pane in SettingsPane.allCases {
      let item = NSTabViewItem(identifier: pane.rawValue)
      item.label = pane.title
      item.view = OptionsPane.inset(pages[pane]!, NSEdgeInsets(top: 20, left: 0, bottom: 4, right: 0))
      tabs.addTabViewItem(item)
    }
  }

  private func attachToolbar() {
    toolbar.delegate = self
    toolbar.allowsUserCustomization = false
    toolbar.displayMode = .iconAndLabel
    window.toolbar = toolbar
    window.toolbarStyle = .preference
  }

  private func layOutContent() {
    let resetButton = NSButton(title: "Reset to Defaults…", target: self, action: #selector(confirmReset))
    let content = NSStackView(views: [tabs, resetButton, Signature.shared.creditButton()])
    content.orientation = .vertical
    content.alignment = .leading
    content.spacing = 12
    content.setCustomSpacing(20, after: tabs)
    content.edgeInsets = NSEdgeInsets(top: 0, left: 24, bottom: 16, right: 24)
    window.contentView = content
    let tabWidth = tabs.widthAnchor.constraint(equalToConstant: 600)
    tabHeight = tabs.heightAnchor.constraint(equalToConstant: 600)
    let margin = tabs.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -content.edgeInsets.right)
    NSLayoutConstraint.activate([tabWidth, tabHeight, margin])
    tabWidth.constant = max(460, tabs.tabViewItems.compactMap { $0.view?.fittingSize.width }.max() ?? 0)
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    SettingsPane.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarAllowedItemIdentifiers(toolbar) }

  func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarAllowedItemIdentifiers(toolbar) }

  func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
    guard let pane = SettingsPane(rawValue: itemIdentifier.rawValue) else { return nil }
    let item = NSToolbarItem(itemIdentifier: itemIdentifier)
    item.label = pane.title
    item.image = pane.glyph.image(18, label: pane.title)
    item.target = self
    item.action = #selector(paneChosen(_:))
    return item
  }

  /// Coming back from System Settings, a grant may have changed.
  @objc private func becameKey() { panes.forEach { $0.refreshAccess() } }

  @objc private func paneChosen(_ sender: NSToolbarItem) { tabs.selectTabViewItem(withIdentifier: sender.itemIdentifier.rawValue) }

  func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
    guard let pane = SettingsPane(rawValue: tabViewItem?.identifier as? String ?? "") else { return }
    UserDefaults.standard.set(pane.rawValue, forKey: Self.paneKey)
    shown(pane, animate: window.isVisible)
  }

  private func shown(_ pane: SettingsPane, animate: Bool) {
    window.title = pane.title
    toolbar.selectedItemIdentifier = NSToolbarItem.Identifier(pane.rawValue)
    fit(animate: animate)
  }

  /// Fits the window to the chosen pane and keeps its top edge where it was.
  private func fit(animate: Bool) {
    guard let page = tabs.selectedTabViewItem?.view, let content = window.contentView else { return }
    tabHeight.constant = page.fittingSize.height
    let size = content.fittingSize
    let inside = window.contentRect(forFrameRect: window.frame)
    let extra = NSSize(width: window.frame.width - inside.width, height: window.frame.height - inside.height)
    let height = size.height + extra.height
    let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - height, width: size.width + extra.width, height: height)
    guard animate, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return window.setFrame(frame, display: true) }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.2
      context.timingFunction = CAMediaTimingFunction(controlPoints: 0.77, 0, 0.175, 1)
      window.animator().setFrame(frame, display: true)
    }
  }

  func close() { window.close() }

  static func resetAlert() -> NSAlert {
    let alert = NSAlert()
    alert.messageText = "Reset all EyeBreak settings?"
    alert.informativeText = "Every setting goes back to its default. Your menu bar spot and Start at Login stay as they are."
    alert.addButton(withTitle: "Reset")
    alert.addButton(withTitle: "Cancel")
    alert.buttons[0].hasDestructiveAction = true
    return alert
  }

  @objc private func confirmReset() {
    Self.resetAlert().beginSheetModal(for: window) { [weak self] response in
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

import AppKit
import EyeBreakCore

/// The Settings controls for one reminder. Every change is saved at once through `onChange`.
final class ReminderSection: NSObject {
  static let minuteChoices = [1, 2, 3, 5, 10, 15, 20, 30]

  let kind: ReminderKind
  let view = NSStackView()
  private(set) var config: ReminderConfig
  private let onChange: (ReminderConfig) -> Void
  private let onPreview: (ReminderConfig) -> Void

  private let enabled = NSSwitch()
  private let every = NSPopUpButton()
  private let size = NSPopUpButton()
  private let sound = NSPopUpButton()
  private var cellButtons: [GridCell: NSButton] = [:]

  init(kind: ReminderKind, config: ReminderConfig, onChange: @escaping (ReminderConfig) -> Void,
       onPreview: @escaping (ReminderConfig) -> Void) {
    self.kind = kind
    self.config = config
    self.onChange = onChange
    self.onPreview = onPreview
    super.init()
    build()
    refresh()
  }

  var controls: [NSControl] { [every, size, sound] + Array(cellButtons.values) }

  private var heading: (title: String, detail: String) {
    switch kind {
    case .blink: ("Blink", "A small card that reminds you to rest your eyes.")
    case .posture: ("Posture", "A small card that reminds you to sit tall.")
    }
  }

  private func build() {
    let title = NSTextField(labelWithString: heading.title)
    title.font = .boldSystemFont(ofSize: 13)
    let detail = NSTextField(wrappingLabelWithString: heading.detail)
    detail.textColor = .secondaryLabelColor
    detail.font = .systemFont(ofSize: 11)
    detail.preferredMaxLayoutWidth = 260
    let preview = NSButton(title: "Preview", image: symbol("play.circle"), target: self, action: #selector(previewed))
    preview.imagePosition = .imageLeading
    preview.bezelStyle = .rounded
    preview.controlSize = .small

    enabled.target = self
    enabled.action = #selector(changed)
    enabled.setAccessibilityLabel("\(heading.title) enabled")
    fill(every, minuteTitles())
    fill(size, ReminderSize.allCases.map(\.title))
    fill(sound, ReminderSound.allCases.map(\.title))
    for popup in [every, size, sound] {
      popup.target = self
      popup.action = #selector(changed)
      popup.controlSize = .small
    }
    every.setAccessibilityLabel("\(heading.title) interval")
    size.setAccessibilityLabel("\(heading.title) size")
    sound.setAccessibilityLabel("\(heading.title) sound")

    let rows = NSGridView(views: [
      [label("Enabled"), enabled],
      [label("Show every"), every],
      [label("Size"), size],
      [label("Position"), positionGrid()],
      [label("Sound"), sound],
    ])
    rows.rowSpacing = 8
    rows.columnSpacing = 10
    rows.column(at: 0).xPlacement = .trailing
    rows.rowAlignment = .firstBaseline
    rows.row(at: 3).yPlacement = .top

    view.orientation = .vertical
    view.alignment = .leading
    view.spacing = 8
    view.setViews([title, detail, preview, rows], in: .top)
  }

  private func minuteTitles() -> [String] { Self.minuteChoices.map { $0 == 1 ? "1 minute" : "\($0) minutes" } }

  private func fill(_ popup: NSPopUpButton, _ titles: [String]) {
    popup.removeAllItems()
    popup.addItems(withTitles: titles)
  }

  private func label(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = .systemFont(ofSize: 12)
    return field
  }

  private func symbol(_ name: String) -> NSImage {
    NSImage(systemSymbolName: name, accessibilityDescription: nil) ?? NSImage()
  }

  private func positionGrid() -> NSView {
    let cells = GridCell.allCases.map { cell -> NSButton in
      let button = NSButton(title: "", image: NSImage(), target: self, action: #selector(cellChosen(_:)))
      button.isBordered = false
      button.imagePosition = .imageOnly
      button.setAccessibilityLabel(cell.title)
      button.setAccessibilityRole(.radioButton)
      button.toolTip = cell.title
      button.identifier = NSUserInterfaceItemIdentifier(cell.rawValue)
      cellButtons[cell] = button
      return button
    }
    let grid = NSGridView(views: stride(from: 0, to: 9, by: 3).map { Array(cells[$0..<$0 + 3]) })
    grid.rowSpacing = 2
    grid.columnSpacing = 2
    return grid
  }

  /// Puts the config on the controls.
  private func refresh() {
    enabled.state = config.enabled ? .on : .off
    let minutes = config.everySeconds / 60
    if config.everySeconds % 60 == 0, let index = Self.minuteChoices.firstIndex(of: minutes) {
      every.selectItem(at: index)
    } else {
      every.insertItem(withTitle: "\(config.everySeconds) seconds", at: 0)
      every.selectItem(at: 0)
    }
    size.selectItem(at: ReminderSize.allCases.firstIndex(of: config.size) ?? 1)
    sound.selectItem(at: ReminderSound.allCases.firstIndex(of: config.sound) ?? 0)
    for (cell, button) in cellButtons {
      let chosen = cell == config.position
      button.image = symbol(chosen ? "circle.inset.filled" : "circle")
      button.setAccessibilityValue(chosen ? 1 : 0)
    }
    for control in controls { control.isEnabled = config.enabled }
  }

  @objc private func changed() {
    let hasCustom = every.numberOfItems > Self.minuteChoices.count
    let index = every.indexOfSelectedItem - (hasCustom ? 1 : 0)
    let everySeconds = Self.minuteChoices.indices.contains(index) ? Self.minuteChoices[index] * 60 : config.everySeconds
    let chosenSound = ReminderSound.allCases[sound.indexOfSelectedItem]
    let soundChanged = chosenSound != config.sound
    config = ReminderConfig(
      enabled: enabled.state == .on, everySeconds: everySeconds,
      size: ReminderSize.allCases[size.indexOfSelectedItem], position: config.position, sound: chosenSound)
    if hasCustom, index >= 0 { every.removeItem(at: 0) }
    refresh()
    if soundChanged { chosenSound.play() }
    onChange(config)
  }

  @objc private func cellChosen(_ sender: NSButton) {
    guard let cell = GridCell(rawValue: sender.identifier?.rawValue ?? "") else { return }
    config.position = cell
    refresh()
    onChange(config)
  }

  @objc private func previewed() { onPreview(config) }
}

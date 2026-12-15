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
  /// The labelled rows, so Settings can line their labels up with every other pane.
  let grid = NSGridView()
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
    title.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
    let detail = NSTextField(labelWithString: heading.detail)
    detail.textColor = .secondaryLabelColor
    detail.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    let preview = NSButton(title: "Preview", target: self, action: #selector(previewed))
    preview.bezelStyle = .push

    enabled.target = self
    enabled.action = #selector(changed)
    enabled.controlSize = .small
    enabled.setAccessibilityLabel("\(heading.title) enabled")
    fill(every, minuteTitles())
    fill(size, ReminderSize.allCases.map(\.title))
    fill(sound, ReminderSound.allCases.map(\.title))
    for popup in [every, size, sound] {
      popup.target = self
      popup.action = #selector(changed)
    }
    every.setAccessibilityLabel("\(heading.title) interval")
    size.setAccessibilityLabel("\(heading.title) size")
    sound.setAccessibilityLabel("\(heading.title) sound")

    grid.addRow(with: [label("Show every:"), every])
    grid.addRow(with: [label("Size:"), size])
    grid.addRow(with: [label("Position:"), positionGrid()])
    grid.addRow(with: [label("Sound:"), sound])
    grid.addRow(with: [NSGridCell.emptyContentView, preview])
    grid.rowSpacing = 8
    grid.columnSpacing = 8
    grid.column(at: 0).xPlacement = .trailing
    grid.rowAlignment = .firstBaseline
    grid.row(at: 2).yPlacement = .top

    let spacer = NSView()
    spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
    let header = NSStackView(views: [title, spacer, enabled])
    header.alignment = .centerY
    view.orientation = .vertical
    view.alignment = .leading
    view.spacing = 4
    view.setViews([header, detail, grid], in: .top)
    view.setCustomSpacing(12, after: detail)
    header.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
  }

  private func minuteTitles() -> [String] { Self.minuteChoices.map { $0 == 1 ? "1 minute" : "\($0) minutes" } }

  private func fill(_ popup: NSPopUpButton, _ titles: [String]) {
    popup.removeAllItems()
    popup.addItems(withTitles: titles)
  }

  private func label(_ text: String) -> NSTextField { NSTextField(labelWithString: text) }

  /// The box glyph at its full grid width, so a cell fills its 24 × 16 pt button.
  private static func cellImage(filled: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 24, height: 16), flipped: false) { rect in
      Glyph.box.draw(in: NSRect(x: rect.minX, y: rect.midY - 12, width: 24, height: 24), filled: filled)
      return true
    }
    image.isTemplate = true
    return image
  }

  /// Nine screen-shaped cells inside a frame that reads as a display.
  private func positionGrid() -> NSView {
    let cells = GridCell.allCases.map { cell -> NSButton in
      let button = NSButton(title: "", image: NSImage(), target: self, action: #selector(cellChosen(_:)))
      button.isBordered = false
      button.setButtonType(.momentaryChange)
      button.imagePosition = .imageOnly
      button.imageScaling = .scaleProportionallyUpOrDown
      button.setAccessibilityLabel(cell.title)
      button.setAccessibilityRole(.radioButton)
      button.toolTip = cell.title
      button.identifier = NSUserInterfaceItemIdentifier(cell.rawValue)
      button.widthAnchor.constraint(equalToConstant: 24).isActive = true
      button.heightAnchor.constraint(equalToConstant: 16).isActive = true
      cellButtons[cell] = button
      return button
    }
    let grid = NSGridView(views: stride(from: 0, to: 9, by: 3).map { Array(cells[$0..<$0 + 3]) })
    grid.rowSpacing = 3
    grid.columnSpacing = 3
    let frame = NSBox()
    frame.boxType = .custom
    frame.borderColor = .separatorColor
    frame.borderWidth = 1
    frame.cornerRadius = 5
    frame.titlePosition = .noTitle
    frame.contentViewMargins = NSSize(width: 4, height: 4)
    frame.contentView = grid
    return frame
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
      button.image = Self.cellImage(filled: chosen)
      button.contentTintColor = chosen ? .controlAccentColor : .tertiaryLabelColor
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

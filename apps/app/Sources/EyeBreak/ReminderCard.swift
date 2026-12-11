import AppKit
import EyeBreakCore

extension ReminderKind {
  var symbolName: String {
    switch self {
    case .blink: "eye"
    case .posture: "arrow.up.to.line"
    }
  }

  var cardTitle: String {
    switch self {
    case .blink: "Blink"
    case .posture: "Sit up straight"
    }
  }

  var cardLine: String {
    switch self {
    case .blink: "Close your eyes slowly, a few times."
    case .posture: "Shoulders back, screen at eye level."
    }
  }

  var windowTitle: String { "EyeBreak \(key)" }
}

enum CardLayout {
  static let margin: CGFloat = 24

  /// Where a card of `size` sits in `cell` of `visible`. AppKit's y axis grows upward.
  static func frame(size: CGSize, cell: GridCell, in visible: CGRect, margin: CGFloat = margin) -> CGRect {
    let x: CGFloat
    switch cell.column {
    case 0: x = visible.minX + margin
    case 1: x = visible.midX - size.width / 2
    default: x = visible.maxX - margin - size.width
    }
    let y: CGFloat
    switch cell.row {
    case 0: y = visible.maxY - margin - size.height
    case 1: y = visible.midY - size.height / 2
    default: y = visible.minY + margin
    }
    return CGRect(origin: CGPoint(x: x, y: y), size: size)
  }
}

/// A card that is never key or main, so typing is never interrupted.
final class ReminderPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init(kind: ReminderKind, config: ReminderConfig, visibleFrame: CGRect) {
    let size = CGSize(width: config.size.width, height: config.size.height)
    super.init(
      contentRect: CardLayout.frame(size: size, cell: config.position, in: visibleFrame),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    title = kind.windowTitle
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    ignoresMouseEvents = true
    level = .statusBar
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    hidesOnDeactivate = false
    sharingType = .none
    appearance = NSAppearance(named: .darkAqua)
    contentView = ReminderPanel.content(kind: kind, size: config.size)
  }

  private static func content(kind: ReminderKind, size: ReminderSize) -> NSView {
    let scale = size.width / ReminderSize.medium.width
    let effect = NSVisualEffectView()
    effect.material = .hudWindow
    effect.blendingMode = .behindWindow
    effect.state = .active
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 18
    effect.layer?.masksToBounds = true

    let icon = NSImageView()
    let symbol = NSImage.SymbolConfiguration(pointSize: 28 * scale, weight: .regular)
    icon.image = NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: nil)?.withSymbolConfiguration(symbol)
    icon.contentTintColor = .white
    icon.setContentHuggingPriority(.required, for: .horizontal)

    let title = NSTextField(labelWithString: kind.cardTitle)
    title.font = .systemFont(ofSize: 16 * scale, weight: .semibold)
    let line = NSTextField(wrappingLabelWithString: kind.cardLine)
    line.font = .systemFont(ofSize: max(12 * scale, 11))
    line.textColor = NSColor.white.withAlphaComponent(0.8)
    line.maximumNumberOfLines = 2
    let text = NSStackView(views: [title, line])
    text.orientation = .vertical
    text.alignment = .leading
    text.spacing = 3

    let row = NSStackView(views: [icon, text])
    row.spacing = 14 * scale
    row.alignment = .centerY
    row.translatesAutoresizingMaskIntoConstraints = false
    effect.addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: effect.leadingAnchor, constant: 18 * scale),
      row.trailingAnchor.constraint(equalTo: effect.trailingAnchor, constant: -18 * scale),
      row.centerYAnchor.constraint(equalTo: effect.centerYAnchor),
    ])
    return effect
  }
}

/// A full-screen veil that dims a screen a little while a card shows. It never takes the mouse or keys.
final class DimPanel: NSPanel {
  static let alpha: CGFloat = 0.25
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  init(screen: NSScreen) {
    super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    title = "EyeBreak dim"
    isReleasedWhenClosed = false
    isOpaque = false
    backgroundColor = .black
    ignoresMouseEvents = true
    hasShadow = false
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    hidesOnDeactivate = false
    sharingType = .none
    setFrame(screen.frame, display: false)
  }
}

/// Shows reminder cards one per kind. A card fades in, stays, fades out, then its windows are released.
final class ReminderCards {
  static let fadeIn: TimeInterval = 0.25
  static let stay: TimeInterval = 4
  static let fadeOut: TimeInterval = 0.2
  /// How far a card travels in from its screen edge as it appears.
  static let travel: CGFloat = 8

  private final class Live {
    let panels: [(NSPanel, CGFloat)]
    let config: ReminderConfig
    var timer: Timer?
    init(panels: [(NSPanel, CGFloat)], config: ReminderConfig) {
      self.panels = panels
      self.config = config
    }
  }

  private var live: [ReminderKind: Live] = [:]

  /// The windows up now, for tests.
  var panels: [NSPanel] { live.values.flatMap { $0.panels.map(\.0) } }

  /// The screens a card shows on: the one that holds the mouse, or every screen.
  static func screens(allScreens: Bool) -> [NSScreen] {
    if allScreens { return NSScreen.screens }
    let inUse = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    return inUse.map { [$0] } ?? []
  }

  /// A card of the same kind already up stays and restarts its stay, without flashing.
  func show(_ kind: ReminderKind, config: ReminderConfig, options: Options) {
    let screens = Self.screens(allScreens: options.remindersOnAllScreens)
    guard !screens.isEmpty else { return }
    if let card = live[kind], card.config == config {
      card.timer?.invalidate()
      for (panel, alpha) in card.panels { fade(panel, to: alpha, duration: Self.fadeIn) }
      config.sound.play()
      return stay(kind, card)
    }
    close(kind)
    var panels: [(NSPanel, CGFloat)] = []
    for screen in screens {
      if options.dimDuringReminders { panels.append((DimPanel(screen: screen), DimPanel.alpha)) }
      panels.append((ReminderPanel(kind: kind, config: config, visibleFrame: screen.visibleFrame), 1))
    }
    let card = Live(panels: panels, config: config)
    live[kind] = card
    let offset = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? .zero : Self.offset(config.position)
    for (panel, alpha) in panels {
      let final = panel.frame
      panel.alphaValue = 0
      if panel is ReminderPanel { panel.setFrame(final.offsetBy(dx: offset.x, dy: offset.y), display: false) }
      panel.orderFrontRegardless()
      fade(panel, to: alpha, duration: Self.fadeIn, frame: panel is ReminderPanel ? final : nil)
    }
    config.sound.play()
    stay(kind, card)
  }

  /// Toward the screen edge the card's cell sits on; the center cell does not move.
  static func offset(_ cell: GridCell) -> CGPoint {
    switch (cell.row, cell.column) {
    case (0, _): CGPoint(x: 0, y: travel)
    case (2, _): CGPoint(x: 0, y: -travel)
    case (_, 0): CGPoint(x: -travel, y: 0)
    case (_, 2): CGPoint(x: travel, y: 0)
    default: .zero
    }
  }

  private func stay(_ kind: ReminderKind, _ card: Live) {
    after(Self.fadeIn + Self.stay, card) { [weak self] in
      for (panel, _) in card.panels { self?.fade(panel, to: 0, duration: Self.fadeOut) }
      self?.after(Self.fadeOut, card) { self?.close(kind) }
    }
  }

  func dismissAll() {
    for kind in Array(live.keys) { close(kind) }
  }

  private func close(_ kind: ReminderKind) {
    guard let card = live.removeValue(forKey: kind) else { return }
    card.timer?.invalidate()
    for (panel, _) in card.panels {
      panel.orderOut(nil)
      panel.close()
    }
  }

  private func fade(_ panel: NSPanel, to alpha: CGFloat, duration: TimeInterval, frame: CGRect? = nil) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      context.timingFunction = OverlayController.easeOut
      panel.animator().alphaValue = alpha
      if let frame { panel.animator().setFrame(frame, display: false) }
    }
  }

  private func after(_ seconds: TimeInterval, _ card: Live, _ work: @escaping @MainActor () -> Void) {
    card.timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
      MainActor.assumeIsolated { work() }
    }
  }
}

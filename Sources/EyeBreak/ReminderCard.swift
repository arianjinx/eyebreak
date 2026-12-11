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
    line.font = .systemFont(ofSize: 12 * scale)
    line.textColor = .secondaryLabelColor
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
  static let fadeOut: TimeInterval = 0.4

  private final class Live {
    let panels: [(NSPanel, CGFloat)]
    var timer: Timer?
    init(panels: [(NSPanel, CGFloat)]) { self.panels = panels }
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

  /// A card of the same kind already up restarts.
  func show(_ kind: ReminderKind, config: ReminderConfig, options: Options) {
    let screens = Self.screens(allScreens: options.remindersOnAllScreens)
    guard !screens.isEmpty else { return }
    close(kind)
    var panels: [(NSPanel, CGFloat)] = []
    for screen in screens {
      if options.dimDuringReminders { panels.append((DimPanel(screen: screen), DimPanel.alpha)) }
      panels.append((ReminderPanel(kind: kind, config: config, visibleFrame: screen.visibleFrame), 1))
    }
    let card = Live(panels: panels)
    live[kind] = card
    for (panel, alpha) in panels {
      panel.alphaValue = 0
      panel.orderFrontRegardless()
      fade(panel, to: alpha, duration: Self.fadeIn)
    }
    config.sound.play()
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

  private func fade(_ panel: NSPanel, to alpha: CGFloat, duration: TimeInterval) {
    NSAnimationContext.runAnimationGroup { context in
      context.duration = duration
      panel.animator().alphaValue = alpha
    }
  }

  private func after(_ seconds: TimeInterval, _ card: Live, _ work: @escaping @MainActor () -> Void) {
    card.timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in
      MainActor.assumeIsolated { work() }
    }
  }
}

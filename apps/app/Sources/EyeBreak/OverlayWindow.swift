import AppKit
import EyeBreakCore

/// A borderless window that can take keys, so Esc reaches it.
final class OverlayWindow: NSWindow {
  var onEscape: (() -> Void)?
  var onSkip: (() -> Void)?
  var onLock: (() -> Void)?
  private let skipButton = NSButton(title: "Skip", target: nil, action: nil)
  private let lockButton = NSButton(title: "Lock Screen", target: nil, action: nil)
  private let backdrop = NSImageView()
  private let kindLabel = label(size: 18, weight: .medium, alpha: 0.75)
  private let clockLabel = label(size: 120, weight: .light, alpha: 1, monospaced: true)
  private let hintLabel = label(size: 15, weight: .regular, alpha: 0.8)

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  init(screen: NSScreen) {
    super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    title = "EyeBreak break"
    isReleasedWhenClosed = false
    animationBehavior = .none
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = .black
    setFrame(screen.frame, display: false)
    contentView = makeContent()
  }

  /// What the break screen shows this second.
  struct Face: Equatable {
    var kind: BreakKind
    var remaining: TimeInterval
    var escapePending: Bool
    var escapeHint = "Press Esc again to skip"
    var message = ""
    var skipIn: TimeInterval? = 0
    var showsLock = false
    var imagePath = ""
  }

  func show(kind: BreakKind, remaining: TimeInterval, escapePending: Bool) {
    show(Face(kind: kind, remaining: remaining, escapePending: escapePending))
  }

  func show(_ face: Face) {
    kindLabel.stringValue = "\(Readout.name(face.kind)) break"
    clockLabel.stringValue = Readout.clock(face.remaining)
    let message = face.message.isEmpty ? "Look at something 20 feet away." : face.message
    hintLabel.stringValue = face.escapePending ? face.escapeHint : message
    skipButton.isHidden = face.skipIn == nil
    skipButton.isEnabled = (face.skipIn ?? 0) <= 0
    skipButton.title = (face.skipIn ?? 0) > 0 ? "Skip in \(Int((face.skipIn ?? 0).rounded(.up)))s" : "Skip"
    lockButton.isHidden = !face.showsLock
    if backdrop.toolTip != face.imagePath {
      backdrop.toolTip = face.imagePath
      backdrop.image = face.imagePath.isEmpty ? nil : NSImage(contentsOfFile: face.imagePath)
    }
  }

  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 { onEscape?() } else { super.keyDown(with: event) }
  }

  private func makeContent() -> NSView {
    let blur = NSVisualEffectView()
    blur.material = .fullScreenUI
    blur.blendingMode = .behindWindow
    blur.state = .active
    let tint = NSView()
    tint.wantsLayer = true
    tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.7).cgColor
    let skip = skipButton
    skip.target = self
    skip.action = #selector(skipPressed)
    lockButton.target = self
    lockButton.action = #selector(lockPressed)
    lockButton.isHidden = true
    for button in [skip, lockButton] {
      button.bezelStyle = .rounded
      button.controlSize = .large
      button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize(for: .large), weight: .regular)
    }
    skip.setAccessibilityLabel("Skip break")
    let widest = NSButton(title: "Skip in 88s", target: nil, action: nil)
    widest.controlSize = .large
    widest.font = skip.font
    skip.widthAnchor.constraint(greaterThanOrEqualToConstant: widest.fittingSize.width).isActive = true
    backdrop.imageScaling = .scaleProportionallyUpOrDown
    backdrop.alphaValue = 0.5
    setAccessibilityLabel("EyeBreak break")
    let buttons = NSStackView(views: [skip, lockButton])
    buttons.spacing = 12
    buttons.detachesHiddenViews = true
    buttons.setHuggingPriority(.required, for: .horizontal)
    let stack = NSStackView(views: [kindLabel, clockLabel, hintLabel, buttons])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 20
    stack.setCustomSpacing(32, after: hintLabel)
    for view in [backdrop, tint, stack] {
      view.translatesAutoresizingMaskIntoConstraints = false
      blur.addSubview(view)
    }
    NSLayoutConstraint.activate([
      backdrop.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: blur.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
      tint.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
      tint.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
      tint.topAnchor.constraint(equalTo: blur.topAnchor),
      tint.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
      stack.centerXAnchor.constraint(equalTo: blur.centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: blur.centerYAnchor),
    ])
    return blur
  }

  @objc private func skipPressed() { onSkip?() }
  @objc private func lockPressed() { onLock?() }

  private static func label(size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, monospaced: Bool = false) -> NSTextField {
    let field = NSTextField(labelWithString: "")
    field.font = monospaced
      ? .monospacedDigitSystemFont(ofSize: size, weight: weight)
      : .systemFont(ofSize: size, weight: weight)
    field.textColor = NSColor.white.withAlphaComponent(alpha)
    return field
  }
}

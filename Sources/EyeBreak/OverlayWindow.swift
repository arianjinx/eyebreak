import AppKit
import EyeBreakCore

/// A borderless window that can take keys, so Esc reaches it.
final class OverlayWindow: NSWindow {
  var onEscape: (() -> Void)?
  var onSkip: (() -> Void)?
  private let kindLabel = label(size: 18, weight: .medium, alpha: 0.7)
  private let clockLabel = label(size: 120, weight: .thin, alpha: 1, monospaced: true)
  private let hintLabel = label(size: 15, weight: .regular, alpha: 0.5)

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  init(screen: NSScreen) {
    super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    title = "EyeBreak break"
    isReleasedWhenClosed = false
    level = .screenSaver
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    appearance = NSAppearance(named: .darkAqua)
    backgroundColor = .black
    setFrame(screen.frame, display: false)
    contentView = makeContent()
  }

  func show(kind: BreakKind, remaining: TimeInterval, escapePending: Bool) {
    kindLabel.stringValue = "\(Readout.name(kind)) break"
    clockLabel.stringValue = Readout.clock(remaining)
    hintLabel.stringValue = escapePending ? "Press Esc again to skip" : "Look at something 20 feet away."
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
    tint.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.6).cgColor
    let skip = NSButton(title: "Skip", target: self, action: #selector(skipPressed))
    skip.bezelStyle = .rounded
    skip.setAccessibilityLabel("Skip break")
    setAccessibilityLabel("EyeBreak break")
    let stack = NSStackView(views: [kindLabel, clockLabel, hintLabel, skip])
    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 20
    stack.setCustomSpacing(32, after: hintLabel)
    for view in [tint, stack] {
      view.translatesAutoresizingMaskIntoConstraints = false
      blur.addSubview(view)
    }
    NSLayoutConstraint.activate([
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

  private static func label(size: CGFloat, weight: NSFont.Weight, alpha: CGFloat, monospaced: Bool = false) -> NSTextField {
    let field = NSTextField(labelWithString: "")
    field.font = monospaced
      ? .monospacedDigitSystemFont(ofSize: size, weight: weight)
      : .systemFont(ofSize: size, weight: weight)
    field.textColor = NSColor.white.withAlphaComponent(alpha)
    return field
  }
}

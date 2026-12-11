import AppKit
import Testing
@testable import EyeBreak

@MainActor
@Suite struct OverlayInput {
  let window: OverlayWindow

  init() throws {
    _ = NSApplication.shared
    window = OverlayWindow(screen: try #require(NSScreen.main))
  }

  @Test func theSkipButtonSkips() throws {
    var skipped = 0
    window.onSkip = { skipped += 1 }
    let skip = try #require(buttons(in: window.contentView).first { $0.title == "Skip" })
    skip.performClick(nil)
    #expect(skipped == 1)
    #expect(window.isVisible == false)
  }

  @Test func escapeReachesTheOverlayAndOtherKeysDoNot() throws {
    var escapes = 0
    window.onEscape = { escapes += 1 }
    window.keyDown(with: try key(code: 53, characters: "\u{1b}"))
    window.keyDown(with: try key(code: 0, characters: "a"))
    #expect(escapes == 1)
  }

  @Test func theOverlayCoversItsScreenAboveNormalWindows() throws {
    let screen = try #require(NSScreen.main)
    #expect(window.frame == screen.frame)
    #expect(window.level == .screenSaver)
    #expect(window.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
    #expect(window.canBecomeKey)
  }

  private func buttons(in view: NSView?) -> [NSButton] {
    guard let view else { return [] }
    return (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
  }

  private func key(code: UInt16, characters: String) throws -> NSEvent {
    try #require(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
      context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
  }
}

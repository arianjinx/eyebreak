import AppKit
import Testing
import EyeBreakCore
@testable import EyeBreak

@MainActor
@Suite struct ReminderCardTests {
  let screen = CGRect(x: 100, y: 50, width: 1440, height: 900)

  init() { _ = NSApplication.shared }

  @Test(arguments: ReminderSize.allCases, GridCell.allCases)
  func theCardSitsInItsCellInsideTheMargin(size: ReminderSize, cell: GridCell) {
    let card = CGSize(width: size.width, height: size.height)
    let frame = CardLayout.frame(size: card, cell: cell, in: screen)
    #expect(frame.size == card)
    #expect(screen.insetBy(dx: 24, dy: 24).contains(frame))
    switch cell.column {
    case 0: #expect(frame.minX == screen.minX + 24)
    case 1: #expect(frame.midX == screen.midX)
    default: #expect(frame.maxX == screen.maxX - 24)
    }
    switch cell.row {
    case 0: #expect(frame.maxY == screen.maxY - 24)
    case 1: #expect(frame.midY == screen.midY)
    default: #expect(frame.minY == screen.minY + 24)
    }
  }

  @Test func defaultPositionsNeverOverlap() {
    let frames = ReminderKind.allCases.map { kind in
      CardLayout.frame(size: CGSize(width: ReminderSize.large.width, height: ReminderSize.large.height), cell: kind.defaults.position, in: screen)
    }
    #expect(!frames[0].intersects(frames[1]))
  }

  @Test(arguments: ReminderKind.allCases)
  func theCardNeverTakesFocusOrMouse(kind: ReminderKind) {
    let panel = ReminderPanel(kind: kind, config: kind.defaults, visibleFrame: screen)
    #expect(panel.styleMask.contains(.nonactivatingPanel))
    #expect(panel.styleMask.contains(.borderless))
    #expect(panel.ignoresMouseEvents)
    #expect(panel.level == .statusBar)
    #expect(panel.collectionBehavior == [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle])
    #expect(!panel.hidesOnDeactivate)
    #expect(!panel.canBecomeKey)
    #expect(!panel.canBecomeMain)
    #expect(!panel.isVisible)
    #expect(panel.title == "EyeBreak \(kind.key)")
  }

  @Test func symbolsExistAndShowNoPeopleOrFaces() {
    for kind in ReminderKind.allCases {
      #expect(NSImage(systemSymbolName: kind.symbolName, accessibilityDescription: nil) != nil)
      for banned in ["figure", "person", "face"] { #expect(!kind.symbolName.hasPrefix(banned)) }
    }
  }
}

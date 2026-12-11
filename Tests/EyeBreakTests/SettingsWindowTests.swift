import AppKit
import Testing
import EyeBreakCore
@testable import EyeBreak

@MainActor
@Suite struct ReminderSectionTests {
  init() { _ = NSApplication.shared }

  @Test func turningAReminderOffDisablesItsOtherRowsAndSaves() throws {
    var saved: [ReminderConfig] = []
    let section = ReminderSection(kind: .blink, config: ReminderKind.blink.defaults, onChange: { saved.append($0) }, onPreview: { _ in })
    #expect(section.controls.allSatisfy { $0.isEnabled })
    let toggle = try #require(switches(in: section.view).first)
    toggle.performClick(nil)
    #expect(saved.last?.enabled == false)
    #expect(section.controls.allSatisfy { !$0.isEnabled })
  }

  @Test func choosingACellMovesTheCard() throws {
    var saved: [ReminderConfig] = []
    let section = ReminderSection(kind: .posture, config: ReminderKind.posture.defaults, onChange: { saved.append($0) }, onPreview: { _ in })
    let cell = try #require(buttons(in: section.view).first { $0.accessibilityLabel() == "Top left" })
    cell.performClick(nil)
    #expect(saved.last?.position == .topLeft)
  }

  @Test func everyCellHasALabel() {
    let section = ReminderSection(kind: .blink, config: ReminderKind.blink.defaults, onChange: { _ in }, onPreview: { _ in })
    let labels = Set(buttons(in: section.view).compactMap { $0.accessibilityLabel() })
    #expect(Set(GridCell.allCases.map(\.title)).isSubset(of: labels))
  }

  private func buttons(in view: NSView) -> [NSButton] {
    ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap { buttons(in: $0) }
  }

  private func switches(in view: NSView) -> [NSSwitch] {
    ((view as? NSSwitch).map { [$0] } ?? []) + view.subviews.flatMap { switches(in: $0) }
  }
}

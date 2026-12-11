import AppKit
import EyeBreakCore

/// The popover in place of the menu: a large countdown and the break buttons.
final class CountdownPopover: NSObject {
  private unowned let host: TimerHost
  private let popover = NSPopover()
  private let status = NSTextField(labelWithString: "")
  private let clock = NSTextField(labelWithString: "")
  private let detail = NSTextField(labelWithString: "")
  private lazy var startNow = button("Start break now", #selector(startBreak))
  private lazy var postpone = button("Postpone +5m", #selector(postponeFive))
  private lazy var pause = button("Pause", #selector(togglePause))
  private lazy var skip = button("Skip", #selector(skipBreak))
  private var ticker: Timer?

  init(host: TimerHost) {
    self.host = host
    super.init()
    popover.behavior = .transient
    popover.contentViewController = makeController()
  }

  var buttons: [NSButton] { [startNow, postpone, pause, skip] }

  func toggle(from view: NSView) {
    if popover.isShown { return close() }
    refresh()
    popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    NSApp.activate()
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.refresh() } }
    RunLoop.main.add(timer, forMode: .common)
    ticker = timer
  }

  func close() {
    popover.performClose(nil)
    ticker?.invalidate()
    ticker = nil
  }

  func refresh(at now: Date = .now) {
    let timer = host.timer
    clock.stringValue = Readout.clock(timer.remaining(at: now))
    let kind = timer.upcomingBreak
    detail.stringValue = "\(Readout.name(kind)) break · \(Readout.length(seconds: timer.settings.seconds(of: kind)))"
    var onBreak = false
    switch timer.phase {
    case .focus: status.stringValue = "Break starts in"
    case .onBreak: status.stringValue = "Break ends in"; onBreak = true
    case .paused: status.stringValue = "Paused"
    }
    startNow.isEnabled = !onBreak
    postpone.isEnabled = timer.canPostpone(at: now)
    pause.title = timer.pauseReasons.contains(.user) ? "Resume" : "Pause"
    pause.isEnabled = !onBreak
    skip.isHidden = !onBreak
    skip.isEnabled = timer.canSkip(at: now)
    if !popover.isShown { ticker?.invalidate(); ticker = nil }
  }

  private func makeController() -> NSViewController {
    status.font = .systemFont(ofSize: 13, weight: .medium)
    status.textColor = .secondaryLabelColor
    clock.font = .monospacedDigitSystemFont(ofSize: 48, weight: .light)
    detail.textColor = .secondaryLabelColor
    let row = NSStackView(views: [startNow, postpone, pause, skip])
    row.spacing = 8
    let stack = NSStackView(views: [status, clock, detail, row])
    stack.orientation = .vertical
    stack.spacing = 8
    stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
    let controller = NSViewController()
    controller.view = stack
    return controller
  }

  private func button(_ title: String, _ action: Selector) -> NSButton {
    let button = NSButton(title: title, target: self, action: action)
    button.bezelStyle = .rounded
    return button
  }

  @objc private func startBreak() { host.send(.startBreak) }
  @objc private func postponeFive() { host.send(.postpone(seconds: 300)) }
  @objc private func togglePause() { host.run(.togglePause) }
  @objc private func skipBreak() { host.send(.skipBreak) }
}

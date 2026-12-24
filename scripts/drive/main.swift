// The render driver. scripts/drive.sh compiles it with the app's own shell files, so every picture and menu
// listing comes from the real StatusMenu, CountdownPopover, OverlayWindow, ReminderPanel and Settings window, fed fixed timers.
import AppKit
import EyeBreakCore

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

final class Host: TimerHost {
  var timer: BreakTimer
  var options = Options()
  var talkingTo: [MicrophoneApp] = []
  init(_ timer: BreakTimer) { self.timer = timer }
  func send(_ event: Event) {}
  func run(_ command: Command) {}
  func openSettings() {}
  func update(_ options: Options) { self.options = options }
}

let now = Date()

func timer(_ events: [Event], startedAt start: Date = now) -> BreakTimer {
  var timer = BreakTimer(settings: .standard, now: start)
  for event in events { timer.handle(event, at: now) }
  return timer
}

let states: [(String, BreakTimer, Date)] = [
  ("focus", timer([]), now),
  ("focus, last minute", timer([]), now.addingTimeInterval(19 * 60 + 15)),
  ("short break", timer([.startBreak]), now),
  ("long break", timer([.startLongBreak]), now),
  ("due, microphone in use", timer([.hold], startedAt: now.addingTimeInterval(-20 * 60)), now),
  ("paused", timer([.pause(.user)]), now),
  ("paused for a meeting", timer([.pause(.meeting)]), now),
  ("paused for 30 minutes", timer([.pauseFor(seconds: 1800)]), now),
]

func write(_ rep: NSBitmapImageRep, _ path: String) {
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  print("wrote \(path)")
}

func snapshot(_ view: NSView, _ look: NSAppearance.Name, _ path: String, background: Bool = true) {
  view.appearance = NSAppearance(named: look)
  view.layoutSubtreeIfNeeded()
  if background {
    view.wantsLayer = true
    NSAppearance(named: look)!.performAsCurrentDrawingAppearance {
      view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }
  }
  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
  NSAppearance(named: look)!.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
  write(rep, path)
}

func looks(_ body: (NSAppearance.Name, String) -> Void) {
  for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { body(look, name) }
}

/// Each state's menu bar item, its template image tinted the way the menu bar tints it, beside its title.
func glyph(_ directory: String) {
  let scale: CGFloat = 2, rowHeight: CGFloat = 24, width: CGFloat = 420
  let height = rowHeight * CGFloat(states.count)
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = NSSize(width: width, height: height)
  let host = Host(timer([]))
  let menu = StatusMenu(host: host)
  defer { NSStatusBar.system.removeStatusItem(menu.item) }
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
  for (row, (name, timer, at)) in states.enumerated() {
    menu.update(timer: timer, at: at)
    guard let button = menu.item.button, let image = button.image else { fatalError("the status item has no image") }
    if row == 0 { print("glyph image size \(image.size), font \(button.font?.pointSize ?? 0)") }
    let y = height - rowHeight * CGFloat(row + 1)
    NSColor(white: 0.93, alpha: 1).setFill()
    NSRect(x: 0, y: y, width: 260, height: rowHeight).fill()
    NSColor(white: 0.16, alpha: 1).setFill()
    NSRect(x: 260, y: y, width: 160, height: rowHeight).fill()
    (name as NSString).draw(at: NSPoint(x: 8, y: y + 6), withAttributes: [.font: NSFont.systemFont(ofSize: 11)])
    for (x, color) in [(CGFloat(150), NSColor.black), (CGFloat(275), NSColor.white)] {
      let tinted = NSImage(size: image.size, flipped: false) { rect in
        image.draw(in: rect)
        color.set()
        rect.fill(using: .sourceAtop)
        return true
      }
      tinted.draw(at: NSPoint(x: x, y: y + (rowHeight - image.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
      let font = button.font ?? .menuBarFont(ofSize: 0)
      let text = button.title as NSString
      let size = text.size(withAttributes: [.font: font])
      text.draw(at: NSPoint(x: x + image.size.width, y: y + (rowHeight - size.height) / 2), withAttributes: [.font: font, .foregroundColor: color])
    }
  }
  NSGraphicsContext.restoreGraphicsState()
  write(rep, "\(directory)/glyph.png")
}

func menus() {
  for (name, timer, _) in states where !name.contains("last minute") {
    let host = Host(timer)
    if timer.isWaiting(at: now) { host.talkingTo = [MicrophoneApp(id: "com.example.talk", name: "Talk")] }
    let status = StatusMenu(host: host)
    status.menuNeedsUpdate(status.menu)
    status.menuWillOpen(status.menu)
    status.menuDidClose(status.menu)
    print("menu \(name):")
    for item in status.menu.items where !item.isHidden {
      let key = item.keyEquivalent.isEmpty ? "" : "  ⌘\(item.keyEquivalent.uppercased())"
      let sub = item.submenu.map { "  ▸ " + $0.items.map(\.title).joined(separator: " | ") } ?? ""
      print(item.isSeparatorItem ? "  ----" : "  \(item.title)\(key)\(item.isEnabled ? "" : "  (dim)")\(sub)")
    }
    NSStatusBar.system.removeStatusItem(status.item)
  }
}

func popover(_ directory: String) {
  let anchor = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 40, height: 20), styleMask: .borderless, backing: .buffered, defer: false)
  anchor.orderFrontRegardless()
  for (name, timer, _) in states where ["focus", "short break", "paused"].contains(name) {
    let host = Host(timer)
    let popover = CountdownPopover(host: host)
    let before = Set(NSApp.windows.map(ObjectIdentifier.init))
    popover.toggle(from: anchor.contentView!)
    guard let window = NSApp.windows.first(where: { !before.contains(ObjectIdentifier($0)) }), let view = window.contentView else {
      fatalError("the popover was not shown")
    }
    looks { look, suffix in
      window.appearance = NSAppearance(named: look)
      popover.refresh(at: now)
      snapshot(view, look, "\(directory)/popover-\(name.replacingOccurrences(of: " ", with: "-"))-\(suffix).png")
    }
    popover.close()
  }
  anchor.close()
}

func overlay(_ directory: String) {
  guard let screen = NSScreen.screens.first else { fatalError("no screen") }
  for kind in [BreakKind.short, .long] {
    let window = OverlayWindow(screen: screen)
    window.setFrame(NSRect(x: 0, y: 0, width: 1280, height: 800), display: false)
    var face = OverlayWindow.Face(kind: kind, remaining: kind == .short ? 20 : 300, escapePending: false)
    face.skipIn = kind == .short ? 0 : 7
    face.showsLock = true
    window.show(face)
    let view = window.contentView!
    snapshot(view, .darkAqua, "\(directory)/overlay-\(Readout.name(kind).lowercased()).png", background: false)
    window.close()
  }
}

func card(_ directory: String) {
  for kind in ReminderKind.allCases {
    let panel = ReminderPanel(kind: kind, config: kind.defaults, visibleFrame: NSRect(x: 0, y: 0, width: 1280, height: 800))
    snapshot(panel.contentView!, .darkAqua, "\(directory)/card-\(kind.key).png", background: false)
    panel.close()
  }
}

func settings(_ directory: String, panes: [SettingsPane] = SettingsPane.allCases, host: Host = Host(timer([])), name: String = "settings") {
  for pane in panes {
    UserDefaults.standard.setVolatileDomain([SettingsWindowController.paneKey: pane.rawValue], forName: UserDefaults.argumentDomain)
    let controller = SettingsWindowController(
      settings: .standard, reminders: ReminderStore.loadAll(), host: host,
      apply: { _ in }, applyReminder: { _, _ in }, preview: { _, _ in }, reset: {})
    guard let window = NSApp.windows.last(where: { $0.toolbar?.identifier == "EyeBreakSettings" }),
          let frame = window.contentView?.superview else { fatalError("the Settings window was not created") }
    looks { look, suffix in
      window.appearance = NSAppearance(named: look)
      snapshot(frame, look, "\(directory)/\(name)-\(pane.rawValue)-\(suffix).png")
    }
    controller.close()
  }
}

/// The Notifications and Pausing panes with their settings on and every grant denied, so the missing-grant rows show.
func access(_ directory: String) {
  Access.denied = { _, done in done(true) }
  let host = Host(timer([]))
  host.options.pauseForCalendar = true
  host.options.notifyBreakStart = true
  settings(directory, panes: [.notifications, .pausing], host: host, name: "denied")
}

func sheet(_ directory: String) {
  let alert = SettingsWindowController.resetAlert()
  alert.layout()
  print("alert: \(alert.messageText) | \(alert.informativeText) | \(alert.buttons.map(\.title).joined(separator: ", "))")
  guard let view = alert.window.contentView else { fatalError("the reset alert has no view") }
  looks { look, suffix in snapshot(view, look, "\(directory)/reset-\(suffix).png") }
}

let arguments = CommandLine.arguments
let target = arguments.count > 2 ? arguments[2] : "."
if arguments.count > 2 { try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true) }
switch arguments.count > 1 ? arguments[1] : "" {
case "glyph": glyph(target)
case "settings": settings(target)
case "popover": popover(target)
case "overlay": overlay(target)
case "card": card(target)
case "sheet": sheet(target)
case "access": access(target)
case "menus": menus()
default: exit(2)
}

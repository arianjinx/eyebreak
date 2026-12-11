import AppKit
import EyeBreakCore

/// What the menu, overlay and settings window need from the app: read the timer, send it events.
protocol TimerHost: AnyObject {
  var timer: BreakTimer { get }
  func send(_ event: Event)
  func openSettings()
}

/// Owns the one `BreakTimer`, feeds it every input, and redraws from its phase after each event.
final class AppDelegate: NSObject, NSApplicationDelegate, TimerHost {
  private(set) var timer = BreakTimer(settings: SettingsStore.load(), now: .now)
  private var clock: Timer?
  private lazy var statusMenu = StatusMenu(host: self)
  private lazy var overlay = OverlayController(host: self)
  private var settingsWindow: SettingsWindowController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    LoginItem.registerOnFirstRun()
    observeLockAndSleep()
    statusMenu.update(timer: timer)
    reschedule()
  }

  func send(_ event: Event) {
    timer.handle(event, at: .now)
    statusMenu.update(timer: timer)
    overlay.sync(timer: timer)
    reschedule()
  }

  func openSettings() {
    let controller = settingsWindow ?? SettingsWindowController(settings: timer.settings) { [weak self] settings in
      SettingsStore.save(settings)
      self?.send(.updateSettings(settings))
    }
    settingsWindow = controller
    controller.show()
  }

  /// One timer, aimed at the next moment the readout changes. A paused timer has none.
  private func reschedule() {
    clock?.invalidate()
    clock = nil
    guard let next = Readout.nextRedraw(timer, after: .now) else { return }
    let fire = Timer(fire: next.addingTimeInterval(0.02), interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.send(.tick) }
    }
    fire.tolerance = 0.05
    RunLoop.main.add(fire, forMode: .common)
    clock = fire
  }

  private func observeLockAndSleep() {
    let distributed = DistributedNotificationCenter.default()
    distributed.addObserver(self, selector: #selector(locked), name: .init("com.apple.screenIsLocked"), object: nil)
    distributed.addObserver(self, selector: #selector(unlocked), name: .init("com.apple.screenIsUnlocked"), object: nil)
    let workspace = NSWorkspace.shared.notificationCenter
    workspace.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    workspace.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
  }

  @objc private func locked() { send(.pause(.locked)) }
  @objc private func unlocked() { send(.resume(.locked)) }
  @objc private func willSleep() { send(.pause(.asleep)) }
  @objc private func didWake() { send(.resume(.asleep)) }
}

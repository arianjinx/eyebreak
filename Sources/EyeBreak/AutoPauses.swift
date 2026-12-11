import AppKit
import CoreAudio
import EventKit
import EyeBreakCore
import IOKit.pwr_mgt

/// Watches what the Mac is doing and reports when an automatic pause reason starts or stops.
/// Only the watchers the options turn on run, so with every option off it holds no timer and no listener.
final class AutoPauses {
  private let report: (PauseReason, Bool) -> Void
  private var options = Options()
  private var active: Set<PauseReason> = []
  private var poll: Timer?
  private var calendarTimer: Timer?
  private var frontObserver: NSObjectProtocol?
  private var calendarObserver: NSObjectProtocol?
  private var microphones = Microphones()
  private lazy var events = EKEventStore()
  private var calendarAccess = false

  init(report: @escaping (PauseReason, Bool) -> Void) {
    self.report = report
  }

  func apply(_ new: Options) {
    options = new
    microphones.watch(new.pauseForMeetings) { [weak self] in self?.checkMicrophones() }
    let frontWanted = new.pauseForGames || !new.pauseApps.isEmpty
    if frontWanted, frontObserver == nil {
      frontObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
      ) { [weak self] _ in MainActor.assumeIsolated { self?.checkFront() } }
    } else if !frontWanted, let frontObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(frontObserver)
      self.frontObserver = nil
    }
    let pollWanted = new.pauseForVideo || new.pauseForScreenShare
    if pollWanted, poll == nil {
      let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.checkPolled() } }
      timer.tolerance = 10
      RunLoop.main.add(timer, forMode: .common)
      poll = timer
    } else if !pollWanted {
      poll?.invalidate()
      poll = nil
    }
    applyCalendar()
    checkMicrophones()
    checkFront()
    checkPolled()
  }

  private func set(_ reason: PauseReason, _ on: Bool) {
    guard active.contains(reason) != on else { return }
    if on { active.insert(reason) } else { active.remove(reason) }
    report(reason, on)
  }

  private func checkMicrophones() {
    set(.meeting, options.pauseForMeetings && microphones.inUse(ignoring: options.ignoredMicrophones))
  }

  private func checkFront() {
    let front = NSWorkspace.shared.frontmostApplication
    set(.game, options.pauseForGames && front.map(Self.isGame) == true)
    set(.app, front?.bundleIdentifier.map(options.pauseApps.contains) == true)
  }

  private func checkPolled() {
    set(.video, options.pauseForVideo && Self.videoPlaying(ignoring: options.videoIgnoredApps))
    set(.screenShare, options.pauseForScreenShare && Self.screenWatched())
  }

  static func isGame(_ app: NSRunningApplication) -> Bool {
    guard let url = app.bundleURL, let info = Bundle(url: url)?.infoDictionary else { return false }
    let category = info["LSApplicationCategoryType"] as? String ?? ""
    return category.hasSuffix("games") || info["LSSupportsGameMode"] as? Bool == true
  }

  /// An app holds the display awake, the way players do while a video runs.
  static func videoPlaying(ignoring ignored: [String]) -> Bool {
    var unmanaged: Unmanaged<CFDictionary>?
    guard IOPMCopyAssertionsByProcess(&unmanaged) == kIOReturnSuccess,
          let byProcess = unmanaged?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
    let me = ProcessInfo.processInfo.processIdentifier
    return byProcess.contains { pid, assertions in
      guard pid.int32Value != me,
            let app = NSRunningApplication(processIdentifier: pid.int32Value), app.activationPolicy == .regular,
            !ignored.contains(app.bundleIdentifier ?? "") else { return false }
      return assertions.contains { ($0["AssertType"] as? String) == "PreventUserIdleDisplaySleep" }
    }
  }

  private static let watcherPresent: (@convention(c) () -> Bool)? = {
    guard let symbol = dlsym(dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY), "CGSIsScreenWatcherPresent") else { return nil }
    return unsafeBitCast(symbol, to: (@convention(c) () -> Bool).self)
  }()

  /// Something records or shares the screen.
  static func screenWatched() -> Bool { watcherPresent?() ?? false }

  private func applyCalendar() {
    calendarTimer?.invalidate()
    calendarTimer = nil
    guard options.pauseForCalendar else {
      if let calendarObserver { NotificationCenter.default.removeObserver(calendarObserver) }
      calendarObserver = nil
      set(.calendar, false)
      return
    }
    guard calendarAccess else {
      events.requestFullAccessToEvents { granted, _ in
        Task { @MainActor [weak self] in
          guard let self, granted else { return }
          self.calendarAccess = true
          self.applyCalendar()
        }
      }
      return
    }
    if calendarObserver == nil {
      calendarObserver = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: events, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.applyCalendar() }
      }
    }
    let now = Date.now
    let busy = CalendarBusy.spans(from: calendarEvents(from: now, hours: 24))
    set(.calendar, CalendarBusy.isBusy(busy, at: now))
    guard let next = CalendarBusy.nextChange(busy, after: now) else { return }
    let timer = Timer(fire: next.addingTimeInterval(1), interval: 0, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated { self?.applyCalendar() }
    }
    timer.tolerance = 5
    RunLoop.main.add(timer, forMode: .common)
    calendarTimer = timer
  }

  private func calendarEvents(from now: Date, hours: Double) -> [(Date, Date)] {
    let chosen = events.calendars(for: .event).filter { options.calendars.isEmpty || options.calendars.contains($0.title) }
    guard !chosen.isEmpty else { return [] }
    let predicate = events.predicateForEvents(withStart: now.addingTimeInterval(-hours * 3600), end: now.addingTimeInterval(hours * 3600), calendars: chosen)
    return events.events(matching: predicate)
      .filter { !$0.isAllDay && $0.availability != .free }
      .map { ($0.startDate, $0.endDate) }
  }

  /// The names of the Mac's microphones, for the Settings hint.
  static func microphoneNames() -> [String] { Microphones.devices().map(\.name) }
}

/// Calendar events as busy spans: whether one covers a moment, and when that next changes.
enum CalendarBusy {
  static func spans(from events: [(Date, Date)]) -> [(Date, Date)] {
    events.filter { $0.0 < $0.1 }.sorted { $0.0 < $1.0 }
  }

  static func isBusy(_ spans: [(Date, Date)], at now: Date) -> Bool {
    spans.contains { $0.0 <= now && now < $0.1 }
  }

  static func nextChange(_ spans: [(Date, Date)], after now: Date) -> Date? {
    spans.flatMap { [$0.0, $0.1] }.filter { $0 > now }.min()
  }
}

/// Input devices and whether any app records from one, through CoreAudio's change listeners.
struct Microphones {
  struct Device { let id: AudioObjectID; let name: String }

  private var listening: [AudioObjectID] = []
  private var onChange: (() -> Void)?
  private var block: AudioObjectPropertyListenerBlock?

  mutating func watch(_ on: Bool, onChange: @escaping () -> Void) {
    for id in listening { remove(id) }
    listening = []
    self.onChange = nil
    guard on else { return }
    self.onChange = onChange
    let callback: AudioObjectPropertyListenerBlock = { _, _ in DispatchQueue.main.async { MainActor.assumeIsolated { onChange() } } }
    block = callback
    var list = Self.address(kAudioHardwarePropertyDevices)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, .main, callback)
    listening = [AudioObjectID(kAudioObjectSystemObject)] + Self.devices().map(\.id)
    for device in Self.devices() {
      var running = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
      AudioObjectAddPropertyListenerBlock(device.id, &running, .main, callback)
    }
  }

  private func remove(_ id: AudioObjectID) {
    guard let block else { return }
    var address = Self.address(id == AudioObjectID(kAudioObjectSystemObject) ? kAudioHardwarePropertyDevices : kAudioDevicePropertyDeviceIsRunningSomewhere)
    AudioObjectRemovePropertyListenerBlock(id, &address, .main, block)
  }

  func inUse(ignoring ignored: [String]) -> Bool {
    Self.devices().contains { device in
      guard !ignored.contains(device.name) else { return false }
      var running: UInt32 = 0
      var size = UInt32(MemoryLayout<UInt32>.size)
      var address = Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)
      return AudioObjectGetPropertyData(device.id, &address, 0, nil, &size, &running) == noErr && running != 0
    }
  }

  static func devices() -> [Device] {
    var address = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.filter(hasInput).map { Device(id: $0, name: name(of: $0)) }
  }

  private static func hasInput(_ id: AudioObjectID) -> Bool {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
  }

  private static func name(of id: AudioObjectID) -> String {
    var address = address(kAudioObjectPropertyName)
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name else { return "Microphone" }
    return name.takeRetainedValue() as String
  }

  private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
  }
}

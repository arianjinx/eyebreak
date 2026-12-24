import AppKit
import CoreAudio

/// An app that records from a microphone now. `id` is its bundle id, or its name when it has none.
struct MicrophoneApp: Hashable {
  let id: String
  let name: String
}

/// Which apps record from a microphone, through Core Audio's change listeners. It asks the audio service who
/// records and never opens a microphone, so it needs no permission.
///
/// Core Audio does not announce a change of a process's `IsRunningInput`. It does announce the devices a
/// process records from and whether a device runs, so those are the triggers, and the flag is read after them.
final class Microphones {
  struct Device { let id: AudioObjectID; let name: String }

  private struct Listener {
    let object: AudioObjectID
    var address: AudioObjectPropertyAddress
  }

  /// The system's own speech listener, which is not the person talking to an app.
  private static let systemListeners: Set<String> = ["com.apple.CoreSpeech", "com.apple.corespeechd"]
  private static let system = AudioObjectID(kAudioObjectSystemObject)
  /// One start or stop sends several calls; they are answered once.
  private static let settle: TimeInterval = 0.1

  private var listeners: [Listener] = []
  private var block: AudioObjectPropertyListenerBlock?
  private var onChange: (() -> Void)?
  private var settling = false

  /// The first Core Audio call in a process takes tens of milliseconds, so launch makes it off the main actor.
  @concurrent nonisolated static func warm() async {
    var address = address(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size)
  }

  func watch(_ on: Bool, onChange: @escaping () -> Void) {
    self.onChange = on ? onChange : nil
    if on { listen() } else { stopListening() }
  }

  /// Listens to every input device and audio process there is now. A change of either list runs it again.
  private func listen() {
    stopListening()
    let callback: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed() } }
    }
    block = callback
    var wanted = [Listener(object: Self.system, address: Self.address(kAudioHardwarePropertyDevices))]
    wanted += Self.devices().map { Listener(object: $0.id, address: Self.address(kAudioDevicePropertyDeviceIsRunningSomewhere)) }
    if #available(macOS 14.2, *) {
      wanted.append(Listener(object: Self.system, address: Self.address(kAudioHardwarePropertyProcessObjectList)))
      wanted += Self.objects(Self.system, kAudioHardwarePropertyProcessObjectList).map {
        Listener(object: $0, address: Self.address(kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput))
      }
    }
    for var listener in wanted { AudioObjectAddPropertyListenerBlock(listener.object, &listener.address, .main, callback) }
    listeners = wanted
  }

  private func stopListening() {
    if let block {
      for var listener in listeners { AudioObjectRemovePropertyListenerBlock(listener.object, &listener.address, .main, block) }
    }
    listeners = []
    block = nil
  }

  private func changed() {
    guard !settling else { return }
    settling = true
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle) { [weak self] in
      MainActor.assumeIsolated {
        guard let self else { return }
        self.settling = false
        guard let onChange = self.onChange else { return }
        self.listen()
        onChange()
      }
    }
  }

  /// The apps recording now, leaving out microphones named in `ignored`.
  func apps(ignoring ignored: [String] = []) -> [MicrophoneApp] {
    let running = Self.devices().filter { !ignored.contains($0.name) && Self.flag($0.id, kAudioDevicePropertyDeviceIsRunningSomewhere) }
    guard !running.isEmpty else { return [] }
    guard #available(macOS 14.2, *) else { return running.map { MicrophoneApp(id: $0.name, name: $0.name) } }
    let ids = Set(running.map(\.id))
    let me = ProcessInfo.processInfo.processIdentifier
    let found = Self.objects(Self.system, kAudioHardwarePropertyProcessObjectList).compactMap { process -> MicrophoneApp? in
      guard Self.flag(process, kAudioProcessPropertyIsRunningInput),
            !ids.isDisjoint(with: Self.objects(process, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeInput)) else { return nil }
      let bundleID = Self.string(process, kAudioProcessPropertyBundleID) ?? ""
      let pid = Self.pid(process)
      guard pid != me, !Self.systemListeners.contains(bundleID) else { return nil }
      return Self.owner(pid: pid, bundleID: bundleID)
    }
    return Set(found).sorted { $0.name < $1.name }
  }

  /// The app a process belongs to: the outermost bundle on its path, so a helper counts as its app.
  private static func owner(pid: pid_t, bundleID: String) -> MicrophoneApp {
    var buffer = [UInt8](repeating: 0, count: 4096)
    let length = Int(proc_pidpath(pid, &buffer, UInt32(buffer.count)))
    let path = String(decoding: buffer.prefix(max(0, length)), as: UTF8.self)
    if let end = path.range(of: ".app/") {
      let url = URL(fileURLWithPath: String(path[..<end.lowerBound]) + ".app")
      let name = url.deletingPathExtension().lastPathComponent
      return MicrophoneApp(id: Bundle(url: url)?.bundleIdentifier ?? name, name: name)
    }
    let tool = path.isEmpty ? "An app" : URL(fileURLWithPath: path).lastPathComponent
    let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? tool
    return MicrophoneApp(id: bundleID.isEmpty ? name : bundleID, name: name)
  }

  /// The devices that have an input.
  static func devices() -> [Device] {
    objects(system, kAudioHardwarePropertyDevices).filter(hasInput)
      .map { Device(id: $0, name: string($0, kAudioObjectPropertyName) ?? "Microphone") }
  }

  private static func hasInput(_ id: AudioObjectID) -> Bool {
    var address = address(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
    var size: UInt32 = 0
    return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
  }

  private static func objects(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> [AudioObjectID] {
    var address = address(selector, scope: scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
  }

  private static func flag(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> Bool {
    var address = address(selector)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
  }

  @available(macOS 14.2, *)
  private static func pid(_ process: AudioObjectID) -> pid_t {
    var address = address(kAudioProcessPropertyPID)
    var value: pid_t = -1
    var size = UInt32(MemoryLayout<pid_t>.size)
    return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &value) == noErr ? value : -1
  }

  private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = address(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
    return value?.takeRetainedValue() as String?
  }

  private nonisolated static func address(
    _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
  ) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
  }
}

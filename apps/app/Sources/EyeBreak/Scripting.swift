import AppKit
import Carbon.HIToolbox
import EyeBreakCore

/// Every AppleScript command in EyeBreak.sdef runs through this one class.
@objc(EyeBreakScriptCommand)
nonisolated final class EyeBreakScriptCommand: NSScriptCommand {
  override func performDefaultImplementation() -> Any? {
    let minutes = (evaluatedArguments?["minutes"] as? Int) ?? 0
    guard let command = Self.command(named: commandDescription.commandName, minutes: minutes) else { return nil }
    MainActor.assumeIsolated { CommandBridge.run?(command) }
    return nil
  }

  static func command(named name: String, minutes: Int) -> Command? {
    switch name {
    case "start": .start
    case "stop": .stop
    case "pause": minutes > 0 ? .event(.pauseFor(seconds: minutes * 60)) : .event(.pause(.user))
    case "resume": .event(.resume(.user))
    case "postpone": .event(.postpone(seconds: max(1, minutes) * 60))
    case "start break": .event(.startBreak)
    case "start long break": .event(.startLongBreak)
    case "skip break": .event(.skipBreak)
    case "open settings": .openSettings
    default: nil
    }
  }
}

/// System-wide shortcuts through Carbon hot keys, which need no Accessibility permission.
/// Control-Option-Command with B starts a break, P pauses or resumes, N postpones 5 minutes and S skips.
final class HotKeys {
  static let bindings: [(key: Int, command: Command)] = [
    (kVK_ANSI_B, .event(.startBreak)),
    (kVK_ANSI_P, .togglePause),
    (kVK_ANSI_N, .event(.postpone(seconds: 300))),
    (kVK_ANSI_S, .event(.skipBreak)),
  ]

  private var refs: [EventHotKeyRef] = []
  private var handler: EventHandlerRef?

  func apply(_ on: Bool) {
    for ref in refs { UnregisterEventHotKey(ref) }
    refs = []
    guard on else { return }
    if handler == nil {
      var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
        var id = EventHotKeyID()
        GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        let index = Int(id.id)
        MainActor.assumeIsolated {
          if HotKeys.bindings.indices.contains(index) { CommandBridge.run?(HotKeys.bindings[index].command) }
        }
        return noErr
      }, 1, &spec, nil, &handler)
    }
    let modifiers = UInt32(controlKey | optionKey | cmdKey)
    for (index, binding) in Self.bindings.enumerated() {
      var ref: EventHotKeyRef?
      let id = EventHotKeyID(signature: OSType(0x4559_4252), id: UInt32(index))
      if RegisterEventHotKey(UInt32(binding.key), modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
        refs.append(ref)
      }
    }
  }
}

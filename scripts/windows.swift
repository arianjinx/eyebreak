// Lists the on-screen windows of one process: scripts/windows.swift <pid>
// Prints "level width x height title" per window and exits 1 when it has none.
import CoreGraphics
import Foundation

guard CommandLine.arguments.count == 2, let pid = Int(CommandLine.arguments[1]) else {
  FileHandle.standardError.write(Data("usage: windows.swift <pid>\n".utf8))
  exit(2)
}

let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
let mine = all.filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid }
let screenSaverLevel = Int(CGWindowLevelForKey(.screenSaverWindow))

for window in mine {
  let level = window[kCGWindowLayer as String] as? Int ?? 0
  let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
  let name = window[kCGWindowName as String] as? String ?? ""
  let tag = level == screenSaverLevel ? "screenSaver" : "level \(level)"
  print("\(tag) \(Int(bounds["Width"] ?? 0))x\(Int(bounds["Height"] ?? 0)) \(name)")
}
exit(mine.isEmpty ? 1 : 0)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "EyeBreak",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "EyeBreakCore"),
    .executableTarget(
      name: "EyeBreak",
      dependencies: ["EyeBreakCore"],
      swiftSettings: [.defaultIsolation(MainActor.self)]
    ),
    .testTarget(name: "EyeBreakCoreTests", dependencies: ["EyeBreakCore"]),
    .testTarget(name: "EyeBreakTests", dependencies: ["EyeBreak", "EyeBreakCore"]),
  ]
)

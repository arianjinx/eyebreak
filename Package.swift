// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Jeda",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "JedaCore"),
    .executableTarget(
      name: "Jeda",
      dependencies: ["JedaCore"],
      swiftSettings: [.defaultIsolation(MainActor.self)]
    ),
    .testTarget(name: "JedaCoreTests", dependencies: ["JedaCore"]),
    .testTarget(name: "JedaTests", dependencies: ["Jeda", "JedaCore"]),
  ]
)

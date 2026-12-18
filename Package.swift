// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Kado",
  platforms: [.iOS("27.0"), .macOS("27.0")],
  products: [
    .library(name: "KadoRules", targets: ["KadoRules"]),
    .library(name: "KadoAI", targets: ["KadoAI"]),
    .library(name: "KadoMatchmaking", targets: ["KadoMatchmaking"]),
    .executable(name: "KadoCalibration", targets: ["KadoCalibration"]),
  ],
  targets: [
    .target(name: "KadoRules"),
    .target(name: "KadoAI", dependencies: ["KadoRules"]),
    .target(name: "KadoMatchmaking", dependencies: ["KadoRules", "KadoAI"]),
    .executableTarget(
      name: "KadoCalibration", dependencies: ["KadoRules", "KadoAI", "KadoMatchmaking"]),
    .testTarget(
      name: "KadoMatchmakingTests", dependencies: ["KadoMatchmaking", "KadoRules", "KadoAI"]),
    .testTarget(
      name: "KadoCalibrationTests",
      dependencies: ["KadoCalibration", "KadoAI", "KadoRules", "KadoMatchmaking"]),
    .testTarget(name: "KadoAITests", dependencies: ["KadoAI", "KadoRules"]),
    .testTarget(name: "KadoRulesTests", dependencies: ["KadoRules"]),
  ],
  swiftLanguageModes: [.v6]
)

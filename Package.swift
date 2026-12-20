// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Kado",
  platforms: [.iOS("27.0"), .macOS("27.0")],
  products: [
    .library(name: "KadoRules", targets: ["KadoRules"]),
    .library(name: "KadoAI", targets: ["KadoAI"]),
    .library(name: "KadoNeural", targets: ["KadoNeural"]),
    .library(name: "KadoMatchmaking", targets: ["KadoMatchmaking"]),
    .executable(name: "KadoCalibration", targets: ["KadoCalibration"]),
    .executable(name: "KadoTraining", targets: ["KadoTraining"]),
  ],
  targets: [
    .target(name: "KadoRules"),
    .target(name: "KadoAI", dependencies: ["KadoRules"]),
    .target(
      name: "KadoNeural", dependencies: ["KadoAI", "KadoRules"],
      resources: [
        .copy("Kado.aimodel"), .copy("KadoTree.aimodel"),
        .copy("KadoSpatial.aimodel"), .copy("KadoSpatial.json"),
      ]),
    .target(name: "KadoMatchmaking", dependencies: ["KadoRules", "KadoAI"]),
    .executableTarget(
      name: "KadoTraining", dependencies: ["KadoRules", "KadoAI", "KadoNeural"],
      path: "Training/Export"),
    .executableTarget(
      name: "KadoCalibration",
      dependencies: ["KadoRules", "KadoAI", "KadoMatchmaking", "KadoNeural"]),
    .testTarget(
      name: "KadoMatchmakingTests", dependencies: ["KadoMatchmaking", "KadoRules", "KadoAI"]),
    .testTarget(
      name: "KadoCalibrationTests",
      dependencies: ["KadoCalibration", "KadoAI", "KadoRules", "KadoMatchmaking"]),
    .testTarget(
      name: "KadoNeuralTests", dependencies: ["KadoNeural", "KadoAI", "KadoRules"],
      resources: [
        .copy("Reference.json"), .copy("Refined.json"),
        .copy("KadoSpatial.ref"), .copy("SpatialDecisions.json"), .copy("DeepDecisions.json"),
      ]),
    .testTarget(name: "KadoAITests", dependencies: ["KadoAI", "KadoRules"]),
    .testTarget(name: "KadoRulesTests", dependencies: ["KadoRules"]),
  ],
  swiftLanguageModes: [.v6]
)

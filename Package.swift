// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Kado",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "KadoRules", targets: ["KadoRules"]),
    .library(name: "KadoAI", targets: ["KadoAI"]),
  ],
  targets: [
    .target(name: "KadoRules"),
    .target(name: "KadoAI", dependencies: ["KadoRules"]),
    .testTarget(name: "KadoAITests", dependencies: ["KadoAI", "KadoRules"]),
    .testTarget(name: "KadoRulesTests", dependencies: ["KadoRules"]),
  ],
  swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Kado",
  platforms: [.iOS(.v26), .macOS(.v26)],
  products: [
    .library(name: "KadoRules", targets: ["KadoRules"])
  ],
  targets: [
    .target(name: "KadoRules"),
    .testTarget(name: "KadoRulesTests", dependencies: ["KadoRules"]),
  ],
  swiftLanguageModes: [.v6]
)

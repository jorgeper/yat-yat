// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.iOS("27.2"), .macOS("27.0")],
  products: [
    .library(name: "YatCore", targets: ["YatCore"]),
    .executable(name: "yat", targets: ["yat"]),
  ],
  targets: [
    .target(name: "YatCore"),
    .executableTarget(name: "yat", dependencies: ["YatCore"]),
    .testTarget(name: "YatCoreTests", dependencies: ["YatCore", "yat"]),
  ]
)

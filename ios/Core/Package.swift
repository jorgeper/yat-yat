// swift-tools-version: 6.2
import PackageDescription

let package = Package(
  name: "Core",
  platforms: [.iOS("27.2"), .macOS("27.0")],
  products: [
    .library(name: "YatCore", targets: ["YatCore"]),
    .library(name: "YatDownload", targets: ["YatDownload"]),
    .library(name: "YatEffects", targets: ["YatEffects"]),
    .executable(name: "yat", targets: ["yat"]),
  ],
  targets: [
    .target(name: "YatCore"),
    // On its own, because the keyboard must not contain any networking code.
    .target(name: "YatDownload"),
    // The moving picture of the voice, and its colors. Only drawing, so that a Mac can test it.
    .target(name: "YatEffects"),
    .executableTarget(name: "yat", dependencies: ["YatCore"]),
    .testTarget(name: "YatCoreTests", dependencies: ["YatCore", "yat"]),
    .testTarget(name: "YatDownloadTests", dependencies: ["YatDownload"]),
    .testTarget(name: "YatEffectsTests", dependencies: ["YatEffects"], resources: [.copy("Original")]),
  ]
)

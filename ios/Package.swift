// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MeterCore",
    platforms: [.iOS(.v16), .macOS(.v13)],
    targets: [
        .target(name: "MeterCore", path: "Core", resources: [.copy("profiles.json")]),
        .testTarget(name: "MeterCoreTests", dependencies: ["MeterCore"], path: "Tests")
    ]
)

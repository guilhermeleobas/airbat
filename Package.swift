// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BatteryBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BatteryBar", path: "Sources")
    ]
)

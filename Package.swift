// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BatteryKeeper",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BatteryKeeper", path: "Sources/BatteryKeeper")
    ]
)

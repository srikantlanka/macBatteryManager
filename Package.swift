// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "BatteryManager",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BatteryManager", path: "Sources/BatteryManager")
    ]
)

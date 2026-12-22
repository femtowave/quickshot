// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "QuickShot",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "QuickShotKit"),
        .executableTarget(name: "QuickShot", dependencies: ["QuickShotKit"]),
        .testTarget(name: "QuickShotKitTests", dependencies: ["QuickShotKit"]),
    ]
)

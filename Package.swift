// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BlueBirdLauncher",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "BlueBirdLauncher"),
        .testTarget(name: "BlueBirdLauncherTests", dependencies: ["BlueBirdLauncher"])
    ]
)

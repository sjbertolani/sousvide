// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "OfflineJoule",
    platforms: [.iOS(.v16), .macOS(.v13)],
    products: [
        .library(name: "JouleCore", targets: ["JouleCore"]),
        .library(name: "JouleBluetooth", targets: ["JouleBluetooth"]),
        .executable(name: "joule-probe", targets: ["JouleProbe"])
    ],
    targets: [
        .target(name: "JouleCore"),
        .target(name: "JouleBluetooth", dependencies: ["JouleCore"]),
        .executableTarget(name: "JouleProbe", dependencies: ["JouleBluetooth", "JouleCore"]),
        .testTarget(name: "JouleCoreTests", dependencies: ["JouleCore"])
    ]
)

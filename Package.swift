// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "EasyTurnKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "BccuKit", targets: ["BccuKit"]),
        .library(name: "DashLink", targets: ["DashLink"]),
        .library(name: "Guidance", targets: ["Guidance"]),
        .library(name: "Logbook", targets: ["Logbook"]),
    ],
    targets: [
        // Pure Swift: crypto, payload builders, handshake state machine. Builds on Linux.
        .target(name: "BccuKit"),
        // CoreBluetooth glue. Every source file is wrapped in `#if canImport(CoreBluetooth)`.
        .target(name: "DashLink", dependencies: ["BccuKit"]),
        // Pure Swift: route following, maneuver icons, dash text, shared map links. Builds on Linux.
        .target(name: "Guidance", dependencies: ["BccuKit"]),
        .testTarget(name: "GuidanceTests", dependencies: ["Guidance"]),
        // Pure Swift: trips, fuel, service reminders. Builds on Linux.
        .target(name: "Logbook", dependencies: ["Guidance"]),
        .testTarget(name: "LogbookTests", dependencies: ["Logbook"]),
        .testTarget(
            name: "BccuKitTests",
            dependencies: ["BccuKit"],
            resources: [.copy("Fixtures")]
        ),
        // Runs on macOS; compiles to nothing on Linux.
        .testTarget(name: "DashLinkTests", dependencies: ["DashLink"]),
    ]
)

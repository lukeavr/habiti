// swift-tools-version: 6.0
// HabitiCore: the schedule engine and streak rules (spec section 3).
// Plain Swift with Foundation only, so it builds and tests on Linux too (FP10).
import PackageDescription

let package = Package(
    name: "HabitiCore",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
    ],
    products: [
        .library(name: "HabitiCore", targets: ["HabitiCore"]),
    ],
    targets: [
        .target(name: "HabitiCore"),
        .testTarget(name: "HabitiCoreTests", dependencies: ["HabitiCore"]),
    ]
)

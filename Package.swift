// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacFan",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "macfan", targets: ["macfan"]),
        .executable(name: "MacFanBar", targets: ["MacFanBar"]),
        .library(name: "MacFanSMC", targets: ["MacFanSMC"]),
        .library(name: "MacFanUI", targets: ["MacFanUI"]),
    ],
    targets: [
        .target(
            name: "MacFanSMC",
            path: "Sources/MacFanSMC",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .target(
            name: "MacFanUI",
            dependencies: ["MacFanSMC"],
            path: "Sources/MacFanUI"
        ),
        .executableTarget(
            name: "macfan",
            dependencies: ["MacFanSMC", "MacFanUI"],
            path: "Sources/macfan"
        ),
        .executableTarget(
            name: "MacFanBar",
            dependencies: ["MacFanSMC", "MacFanUI"],
            path: "Sources/MacFanBar"
        ),
        .testTarget(
            name: "MacFanSMCTests",
            dependencies: ["MacFanSMC"],
            path: "Tests/MacFanSMCTests"
        ),
        .testTarget(
            name: "MacFanUITests",
            dependencies: ["MacFanSMC", "MacFanUI"],
            path: "Tests/MacFanUITests"
        ),
    ]
)

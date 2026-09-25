// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacFan",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "macfan", targets: ["macfan"]),
        .executable(name: "MacFanBar", targets: ["MacFanBar"]),
        .library(name: "MacFanSMC", targets: ["MacFanSMC"]),
    ],
    targets: [
        .target(
            name: "MacFanSMC",
            path: "Sources/MacFanSMC",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .executableTarget(
            name: "macfan",
            dependencies: ["MacFanSMC"],
            path: "Sources/macfan"
        ),
        .executableTarget(
            name: "MacFanBar",
            dependencies: ["MacFanSMC"],
            path: "Sources/MacFanBar"
        ),
        .testTarget(
            name: "MacFanSMCTests",
            dependencies: ["MacFanSMC"],
            path: "Tests/MacFanSMCTests"
        ),
    ]
)

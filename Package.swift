// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "ClaudeIsland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClaudeIsland", targets: ["ClaudeIsland"]),
        .library(name: "ClaudeIslandKit", targets: ["ClaudeIslandKit"]),
    ],
    targets: [
        .executableTarget(
            name: "ClaudeIsland",
            dependencies: ["ClaudeIslandKit"]
        ),
        .target(
            name: "ClaudeIslandKit",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("SpriteKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "ClaudeIslandKitTests",
            dependencies: ["ClaudeIslandKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)

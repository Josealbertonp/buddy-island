// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "BuddyIsland",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "BuddyIsland", targets: ["BuddyIsland"]),
        .library(name: "BuddyIslandKit", targets: ["BuddyIslandKit"]),
    ],
    targets: [
        .executableTarget(
            name: "BuddyIsland",
            dependencies: ["BuddyIslandKit"]
        ),
        .target(
            name: "BuddyIslandKit",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("SpriteKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "BuddyIslandKitTests",
            dependencies: ["BuddyIslandKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "appkeeper",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "appkeep", targets: ["AppKeeper"]),
        .executable(name: "AppKeeperNotify", targets: ["AppKeeperNotify"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0")
    ],
    targets: [
        .target(name: "NotifierIPC"),
        .executableTarget(
            name: "AppKeeper",
            dependencies: [
                "NotifierIPC",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        // Resident notification agent - not `appkeep` itself, packaged into
        // AppKeeperNotify.app by Scripts/build-notifier-app.sh. Kept in the
        // same package rather than a second repo: it shares NotifierIPC, the
        // icon assets, and the release/tag cadence with the CLI. See Phase 8
        // in the plan doc.
        .executableTarget(
            name: "AppKeeperNotify",
            dependencies: ["NotifierIPC"],
            swiftSettings: [.unsafeFlags(["-warnings-as-errors"])]
        ),
        .testTarget(
            name: "AppKeeperTests",
            dependencies: ["AppKeeper"],
            resources: [.copy("Fixtures")]
        ),
    ]
)

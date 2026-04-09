// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SonyANCControl",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "SonyHeadphones", targets: ["SonyHeadphones"]),
        .executable(name: "SonyANCControl", targets: ["SonyANCControl"]),
    ],
    targets: [
        .target(
            name: "SonyHeadphones",
            path: "Sources/SonyHeadphones",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
            ]
        ),
        .executableTarget(
            name: "SonyANCControl",
            dependencies: ["SonyHeadphones"],
            path: "Sources/SonyANCControl"
        ),
    ]
)

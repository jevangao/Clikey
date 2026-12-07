// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Clikey",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Clikey", targets: ["Clikey"])
    ],
    targets: [
        .executableTarget(
            name: "Clikey",
            path: "Sources/Clikey",
            linkerSettings: [
                .linkedLibrary("sqlite3"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon")
            ]
        ),
        .testTarget(
            name: "ClikeyTests",
            dependencies: ["Clikey"],
            path: "Tests/ClikeyTests"
        )
    ]
)

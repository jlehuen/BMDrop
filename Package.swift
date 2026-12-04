// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "BMDrop",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "BMDropCore", targets: ["BMDropCore"]),
        .executable(name: "BMDrop", targets: ["BMDropApp"])
    ],
    targets: [
        .target(
            name: "BMDropCore",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "BMDropApp",
            dependencies: ["BMDropCore"]
        ),
        .testTarget(
            name: "BMDropCoreTests",
            dependencies: ["BMDropCore"]
        )
    ]
)

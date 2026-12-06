// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Potterwatch",
    platforms: [.macOS("14.0"), .iOS("26.0")],
    products: [
        .library(name: "PotterwatchCore", targets: ["PotterwatchCore"]),
        .library(name: "PotterwatchAppCore", targets: ["PotterwatchAppCore"]),
        .executable(name: "potterwatch", targets: ["potterwatch"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.12.1"),
    ],
    targets: [
        .target(name: "PotterwatchCore"),
        .target(name: "PotterwatchCLI", dependencies: ["PotterwatchCore"]),
        .executableTarget(name: "potterwatch", dependencies: ["PotterwatchCLI", "PotterwatchCore"]),
        .target(
            name: "PotterwatchAppCore",
            dependencies: ["PotterwatchCore", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(
            name: "PotterwatchCoreTests",
            dependencies: ["PotterwatchCore"],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(
            name: "PotterwatchCLITests",
            dependencies: ["PotterwatchCLI", "PotterwatchCore"]
        ),
        .testTarget(
            name: "PotterwatchAppCoreTests",
            dependencies: ["PotterwatchAppCore", "PotterwatchCore"]
        ),
    ]
)

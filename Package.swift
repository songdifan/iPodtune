// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "iPodTune",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "iPodTuneCore", targets: ["iPodTuneCore"]),
        .executable(name: "iPodTune", targets: ["iPodTune"])
    ],
    targets: [
        .target(
            name: "iPodTuneCore",
            path: "Sources/iPodTuneCore"
        ),
        .executableTarget(
            name: "iPodTune",
            dependencies: ["iPodTuneCore"],
            path: "Sources/iPodTune"
        ),
        .testTarget(
            name: "iPodTuneTests",
            dependencies: ["iPodTuneCore"],
            path: "Tests/iPodTuneTests"
        )
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BloodSwiftBridge",
    platforms: [
        .macOS(.v15),
        .iOS(.v17),
    ],
    products: [
        .library(
            name: "BloodBridge",
            targets: ["BloodBridge"]
        ),
        .executable(
            name: "BloodBenchApp",
            targets: ["BloodBenchApp"]
        ),
    ],
    targets: [
        .binaryTarget(
            name: "BloodCoreBinary",
            path: "Frameworks/BloodCore.xcframework"
        ),
        .target(
            name: "BloodBridge",
            dependencies: ["BloodCoreBinary"]
        ),
        .executableTarget(
            name: "BloodBenchApp",
            dependencies: ["BloodBridge"]
        ),
        .testTarget(
            name: "BloodBridgeTests",
            dependencies: ["BloodBridge"]
        ),
    ]
)

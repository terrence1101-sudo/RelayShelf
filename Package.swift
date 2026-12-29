// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RelayShelf",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "RelayShelf", targets: ["RelayShelf"]),
        .library(name: "RelayCore", targets: ["RelayCore"])
    ],
    targets: [
        .target(name: "RelayCore"),
        .executableTarget(name: "RelayShelf", dependencies: ["RelayCore"]),
        .testTarget(name: "RelayCoreTests", dependencies: ["RelayCore"]),
        .testTarget(name: "RelayShelfTests", dependencies: ["RelayShelf", "RelayCore"])
    ]
)

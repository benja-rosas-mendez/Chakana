// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "chakana",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "AFPClient", targets: ["AFPClient"]),
        .executable(name: "chakana", targets: ["chakana"]),
    ],
    targets: [
        .target(name: "AFPClient"),
        .executableTarget(name: "chakana", dependencies: ["AFPClient"]),
        .testTarget(name: "AFPClientTests", dependencies: ["AFPClient"]),
    ]
)

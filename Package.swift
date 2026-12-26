// swift-tools-version:5.10
import PackageDescription

var products: [Product] = [
    .library(name: "AFPClient", targets: ["AFPClient"]),
    .executable(name: "chakana", targets: ["chakana"]),
]
var targets: [Target] = [
    .target(name: "AFPClient"),
    .executableTarget(name: "chakana", dependencies: ["AFPClient"]),
    .testTarget(name: "AFPClientTests", dependencies: ["AFPClient"]),
]

#if os(macOS)
// The two-pane app. "ChakanaApp" keeps its binary apart from the "chakana" tool
// on case-insensitive disks; scripts/build-app.sh wraps it into Chakana.app.
products.append(.executable(name: "ChakanaApp", targets: ["ChakanaApp"]))
targets.append(.executableTarget(name: "ChakanaApp", dependencies: ["AFPClient"]))
#endif

let package = Package(
    name: "chakana",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)

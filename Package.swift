// swift-tools-version:5.10
import PackageDescription

var products: [Product] = [
    .executable(name: "swab", targets: ["swab"]),
    .library(name: "SwabCore", targets: ["SwabCore"]),
]

var targets: [Target] = [
    .target(name: "SwabCore"),
    .target(name: "SwabCLI", dependencies: ["SwabCore"]),
    .executableTarget(name: "swab", dependencies: ["SwabCLI"]),
    .testTarget(name: "SwabCoreTests", dependencies: ["SwabCore"]),
    .testTarget(name: "SwabCLITests", dependencies: ["SwabCLI"]),
]

#if os(macOS)
// The menu bar app. Its product is SwabApp, not Swab, because APFS is usually
// case-insensitive and "Swab" would collide with the "swab" command in .build.
products.append(.executable(name: "SwabApp", targets: ["SwabApp"]))
targets.append(.executableTarget(name: "SwabApp", dependencies: ["SwabCore"]))
#endif

let package = Package(
    name: "swab",
    platforms: [.macOS(.v14)],
    products: products,
    targets: targets
)

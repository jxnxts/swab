// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Faxina",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Faxina", targets: ["Faxina"]),
        // Installed as /opt/homebrew/bin/faxina. The product cannot be named "faxina"
        // because APFS is usually case-insensitive and would collide with "Faxina".
        .executable(name: "faxina-cli", targets: ["FaxinaCLI"]),
        .library(name: "FaxinaCore", targets: ["FaxinaCore"]),
    ],
    targets: [
        .target(name: "FaxinaCore", path: "Sources/FaxinaCore"),
        .executableTarget(name: "Faxina", dependencies: ["FaxinaCore"], path: "Sources/Faxina"),
        .executableTarget(name: "FaxinaCLI", dependencies: ["FaxinaCore"], path: "Sources/FaxinaCLI"),
    ]
)

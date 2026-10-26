// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Faxina",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Faxina", path: "Sources/Faxina")
    ]
)

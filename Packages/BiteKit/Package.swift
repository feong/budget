// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BiteKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "BiteKit", targets: ["BiteCore", "BiteSkins"]),
    ],
    targets: [
        .target(name: "BiteCore"),
        .target(name: "BiteSkins", dependencies: ["BiteCore"]),
        .executableTarget(name: "SkinSheet", dependencies: ["BiteSkins"]),
        .testTarget(name: "BiteCoreTests", dependencies: ["BiteCore"]),
        .testTarget(name: "BiteSkinsTests", dependencies: ["BiteSkins"]),
    ]
)

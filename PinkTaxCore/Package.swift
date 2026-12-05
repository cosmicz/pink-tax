// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PinkTaxCore",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "PinkTaxCore", targets: ["PinkTaxCore"])],
    targets: [
        .target(name: "PinkTaxCore"),
        .testTarget(name: "PinkTaxCoreTests", dependencies: ["PinkTaxCore"])
    ]
)

// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "FormCoachCore",
    platforms: [.iOS(.v26), .macOS(.v14)],
    products: [
        .library(name: "FormCoachCore", targets: ["FormCoachCore"]),
    ],
    targets: [
        .target(name: "FormCoachCore"),
        .testTarget(name: "FormCoachCoreTests", dependencies: ["FormCoachCore"]),
    ]
)

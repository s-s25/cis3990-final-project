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
        // Re-runs saved sets through the app's rep counter and rules, for the analysis tools. macOS only.
        .executableTarget(name: "formcoach-replay", dependencies: ["FormCoachCore"]),
        .testTarget(name: "FormCoachCoreTests", dependencies: ["FormCoachCore"]),
    ]
)

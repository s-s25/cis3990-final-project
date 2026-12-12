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
        // Re-runs saved sets through the app's rep counter, rules, and optionally the trained models, for the
        // analysis tools. macOS only.
        .executableTarget(name: "formcoach-replay", dependencies: ["FormCoachCore"]),
        // The fixture holds Python's features for a simulated set, from `analysis/feature_fixture.py`.
        .testTarget(
            name: "FormCoachCoreTests",
            dependencies: ["FormCoachCore"],
            resources: [.copy("Resources/feature-fixture.json")]
        ),
    ]
)

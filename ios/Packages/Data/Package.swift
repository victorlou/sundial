// swift-tools-version: 6.2
import PackageDescription

// PowerSync, Supabase, and repository implementations (architecture §3). Imports Domain, never Features.
let package = Package(
    name: "Data",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Data", targets: ["Data"]),
    ],
    dependencies: [
        .package(path: "../Domain"),
        // ADR-001 1b (i). Spikes S1 and S2 ran on 1.16.4 (ADR-014).
        .package(url: "https://github.com/powersync-ja/powersync-swift.git", from: "1.17.0"),
    ],
    targets: [
        .target(name: "Data", dependencies: [
            "Domain",
            .product(name: "PowerSync", package: "powersync-swift"),
        ]),
        .testTarget(name: "DataTests", dependencies: ["Data", "Domain"]),
    ]
)

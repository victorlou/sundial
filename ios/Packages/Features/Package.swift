// swift-tools-version: 6.2
import PackageDescription

// SwiftUI views and @Observable models (architecture §3). Imports Domain, never Data.
let package = Package(
    name: "Features",
    // NFR-08: every user-facing string is in the string catalog.
    defaultLocalization: "en",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "Features", targets: ["Features"]),
    ],
    dependencies: [
        .package(path: "../Domain"),
    ],
    targets: [
        .target(name: "Features", dependencies: ["Domain"], resources: [.process("Resources")]),
        .testTarget(name: "FeaturesTests", dependencies: ["Features", "Domain"]),
    ]
)

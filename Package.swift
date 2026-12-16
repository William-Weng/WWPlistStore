// swift-tools-version: 5.10

import PackageDescription

let package = Package(
    name: "WWPlistStore",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(name: "WWPlistStore", targets: ["WWPlistStore"])
    ],
    targets: [
        .target(name: "WWPlistStore", resources: [.copy("Privacy")])
    ],
    swiftLanguageVersions: [
        .v5
    ]
)

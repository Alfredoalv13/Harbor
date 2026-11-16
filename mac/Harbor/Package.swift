// swift-tools-version:5.9
import PackageDescription

// Native Mac shell for Harbor. The 3D landscape (landscape/dist) renders inside a WKWebView (Metal-backed WebGL);
// everything else (window, sidebar, toolbar, inspector, menus) is SwiftUI/AppKit.
// HarborConnectors holds the read-only revenue and traffic connectors (no UI), so they can be tested without the app.
let package = Package(
    name: "Harbor",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "Harbor", targets: ["Harbor"]),
        .library(name: "HarborConnectors", targets: ["HarborConnectors"]),
        .library(name: "HarborSync", targets: ["HarborSync"]),
        .library(name: "HarborMobile", targets: ["HarborMobile"]),
        .library(name: "HarborDesign", targets: ["HarborDesign"]),
        .library(name: "HarborMarketing", targets: ["HarborMarketing"]),
    ],
    targets: [
        .target(name: "HarborConnectors", path: "Sources/HarborConnectors"),
        .target(name: "HarborSync", path: "Sources/HarborSync"),
        .target(name: "HarborDesign", path: "Sources/HarborDesign"),
        .target(name: "HarborMarketing", path: "Sources/HarborMarketing"),
        .target(name: "HarborMobile", dependencies: ["HarborSync", "HarborDesign", "HarborMarketing"], path: "Sources/HarborMobile"),
        .executableTarget(name: "Harbor", dependencies: ["HarborConnectors", "HarborSync", "HarborDesign", "HarborMarketing"], path: "Sources/Harbor"),
        .testTarget(name: "HarborMarketingTests", dependencies: ["HarborMarketing"], path: "Tests/HarborMarketingTests"),
        .testTarget(name: "HarborDesignTests", dependencies: ["HarborDesign"], path: "Tests/HarborDesignTests"),
        .testTarget(name: "HarborMobileTests", dependencies: ["HarborMobile", "HarborSync", "HarborMarketing"], path: "Tests/HarborMobileTests"),
        .testTarget(name: "HarborSyncTests", dependencies: ["HarborSync"], path: "Tests/HarborSyncTests"),
        .testTarget(name: "HarborTests", dependencies: ["Harbor", "HarborSync"], path: "Tests/HarborTests"),
        .testTarget(name: "HarborConnectorsTests", dependencies: ["HarborConnectors"], path: "Tests/HarborConnectorsTests"),
    ]
)

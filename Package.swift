// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "FocusFlow",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "FocusFlow", targets: ["FocusFlow"])],
    targets: [
        // Pure logic: timer engine, settings models, statistics, audio synthesis. No UI.
        .target(name: "FocusFlowCore", path: "src/Core"),
        // AppKit + SwiftUI application.
        .executableTarget(name: "FocusFlow", dependencies: ["FocusFlowCore"], path: "src/App"),
        .testTarget(name: "FocusFlowCoreTests", dependencies: ["FocusFlowCore"], path: "Tests/FocusFlowCoreTests"),
    ]
)

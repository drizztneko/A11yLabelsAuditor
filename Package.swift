// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "A11yLabelsAuditor",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "A11yLabelsAuditor", targets: ["A11yLabelsAuditor"]),
    ],
    targets: [
        // Models, label mapping and HTML rendering. No XCTest, so it is testable with `swift test`.
        .target(name: "A11yLabelsAuditorCore"),
        // Runs the audits. Link it to UI test targets only.
        .target(
            name: "A11yLabelsAuditor",
            dependencies: ["A11yLabelsAuditorCore"],
            linkerSettings: [.linkedFramework("XCTest", .when(platforms: [.iOS]))]
        ),
        .testTarget(name: "A11yLabelsAuditorCoreTests", dependencies: ["A11yLabelsAuditorCore"]),
    ]
)

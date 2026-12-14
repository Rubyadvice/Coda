// swift-tools-version: 6.0
import PackageDescription

// The SwiftPM package holds Coda's platform-independent core (models + parsing) and its tests,
// so `swift test` runs on any Mac or Linux box. The apps and widgets are built from
// `project.yml` with XcodeGen + Xcode, which compiles these same files into each target.
let package = Package(
    name: "Coda",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "CodaCore", targets: ["CodaCore"])
    ],
    targets: [
        .target(
            name: "CodaCore",
            path: "Sources/CodaCore"
        ),
        .testTarget(
            name: "CodaCoreTests",
            dependencies: ["CodaCore"],
            path: "Tests/CodaCoreTests"
        )
    ]
)

// swift-tools-version:5.9
// solo's teaching engine: pitch/chord/onset detection, tab parsing, curriculum, scoring and the coach.
// The iOS app compiles these same source files directly; this package exists so everything can be
// unit-tested on any machine (including Linux) with `swift test`. Pure Swift, Foundation only.
import PackageDescription

let package = Package(
    name: "SoloCore",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "SoloCore", targets: ["SoloCore"])],
    targets: [
        .target(name: "SoloCore", swiftSettings: [.unsafeFlags(["-Ounchecked"])]),
        .testTarget(name: "SoloCoreTests", dependencies: ["SoloCore"])
    ]
)

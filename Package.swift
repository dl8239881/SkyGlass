// swift-tools-version:5.9
// Linux/macOS-buildable package containing ONLY the platform-neutral Core (models, decoders,
// geo maths, polling policy). Used to unit-test decoders against real captured API JSON
// without a Mac: swift test. The iOS app itself is generated from project.yml (XcodeGen).
import PackageDescription

let package = Package(
    name: "SkyGlassCore",
    products: [.library(name: "SkyGlassCore", targets: ["SkyGlassCore"])],
    targets: [
        .target(name: "SkyGlassCore", path: "SkyGlass/Core"),
        .testTarget(
            name: "SkyGlassCoreTests",
            dependencies: ["SkyGlassCore"],
            path: "Tests/SkyGlassCoreTests",
            resources: [.copy("Fixtures")]
        ),
    ]
)

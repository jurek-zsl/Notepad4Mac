// swift-tools-version: 6.0
import PackageDescription

// DEVKIT=1 builds Notepad4Mac DevKit, the app for making skins, from the same sources (Scripts/build-app.sh does this). The normal app
// neither contains nor links any of its tools; Scripts/check-separation.sh checks that.
let devkit = Context.environment["DEVKIT"] == "1"

let package = Package(
    name: "Notepad4Mac",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "NotepadCore"),
        .target(name: "DevKitCore", dependencies: ["NotepadCore"]),
        .executableTarget(
            name: "Notepad4Mac",
            dependencies: ["NotepadCore", .product(name: "Sparkle", package: "Sparkle")] + (devkit ? ["DevKitCore"] : []),
            swiftSettings: [.swiftLanguageMode(.v5)] + (devkit ? [.define("DEVKIT")] : []),
            // Sparkle.framework is copied into Contents/Frameworks by Scripts/build-app.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "NotepadCoreTests", dependencies: ["NotepadCore"]),
        .testTarget(name: "DevKitCoreTests", dependencies: ["DevKitCore"]),
    ]
)

// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notepad4Mac",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "NotepadCore"),
        .executableTarget(
            name: "Notepad4Mac",
            dependencies: ["NotepadCore", .product(name: "Sparkle", package: "Sparkle")],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Sparkle.framework is copied into Contents/Frameworks by Scripts/build-app.sh.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "NotepadCoreTests", dependencies: ["NotepadCore"]),
    ]
)

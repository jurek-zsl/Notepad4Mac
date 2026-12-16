// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Notepad4Mac",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotepadCore"),
        .executableTarget(
            name: "Notepad4Mac",
            dependencies: ["NotepadCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "NotepadCoreTests", dependencies: ["NotepadCore"]),
    ]
)

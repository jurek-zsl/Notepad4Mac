import XCTest
@testable import NotepadCore

/// Plugins/*.n4mplugin are the files people download. They must install and must match the source they were built from.
final class PluginDownloadsTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func sourceFolder(named name: String) -> URL? {
        ["Resources/Plugins", "Examples/Plugins"].map { root.appendingPathComponent($0).appendingPathComponent(name) }
            .first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("plugin.json").path) }
    }

    func testEveryDownloadInstallsAndMatchesItsSource() throws {
        let folder = root.appendingPathComponent("Plugins")
        let downloads = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "n4mplugin" }
        XCTAssertGreaterThanOrEqual(downloads.count, 6)
        for file in downloads {
            let name = file.deletingPathExtension().lastPathComponent
            let packed = try PluginPackage(zip: Data(contentsOf: file))
            let source = try XCTUnwrap(sourceFolder(named: name), "\(name) has no source folder")
            let original = try PluginPackage(folder: source)
            XCTAssertEqual(packed.manifest.id, original.manifest.id, name)
            XCTAssertEqual(packed.files, original.files, "\(name).n4mplugin is out of date: run Scripts/build-plugin-downloads.sh")
        }
    }

    func testEverySourcePluginHasADownloadAndARow() throws {
        let readme = try String(contentsOf: root.appendingPathComponent("Plugins/README.md"), encoding: .utf8)
        for parent in ["Resources/Plugins", "Examples/Plugins"] {
            let names = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(parent).path).filter { !$0.hasPrefix(".") }
            for name in names {
                XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Plugins/\(name).n4mplugin").path), "\(name) has no download")
                XCTAssertTrue(readme.contains("\(name).n4mplugin"), "Plugins/README.md does not list \(name)")
            }
        }
    }
}

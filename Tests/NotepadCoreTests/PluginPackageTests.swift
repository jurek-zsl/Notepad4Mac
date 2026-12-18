import XCTest
@testable import NotepadCore

final class PluginPackageTests: XCTestCase {
    private let manifest = Data(#"{"id":"dev.example.zen","name":"Zen","version":"1.0.0","apiVersion":1}"#.utf8)
    private let manifestWithMain = #"{"id":"dev.example.zen","name":"Zen","version":"1.0.0","apiVersion":1,"main":"main.js"}"#

    private func zip(_ entries: [(String, String)]) -> Data {
        ZipFixture.build(entries.map { ZipFixture.Entry(name: $0.0, data: Data($0.1.utf8)) })
    }

    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("n4m-plugin-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testReadsZipWithManifestAndMain() throws {
        let data = zip([("plugin.json", manifestWithMain), ("main.js", "n4m.log('hi')"), ("themes/a.json", "{}")])
        let package = try PluginPackage(zip: data)
        XCTAssertEqual(package.manifest.id, "dev.example.zen")
        XCTAssertEqual(String(decoding: package.files["main.js"] ?? Data(), as: UTF8.self), "n4m.log('hi')")
        XCTAssertNotNil(package.files["themes/a.json"])
    }

    func testReadsZipWithSingleTopLevelFolder() throws {
        let data = zip([("zen/plugin.json", String(decoding: manifest, as: UTF8.self)), ("zen/main.js", "1")])
        let package = try PluginPackage(zip: data)
        XCTAssertNotNil(package.files["main.js"])
        XCTAssertNil(package.files["zen/main.js"])
    }

    func testRejectsUnsafeNames() {
        for bad in ["../evil.js", "/abs.js", "a\\b.js", "a/../../b.js"] {
            let data = zip([("plugin.json", String(decoding: manifest, as: UTF8.self)), (bad, "x")])
            XCTAssertThrowsError(try PluginPackage(zip: data), bad) { XCTAssertEqual($0 as? PluginInstallError, .unsafeName(bad), bad) }
        }
    }

    func testIgnoresMacJunk() throws {
        let data = zip([("plugin.json", String(decoding: manifest, as: UTF8.self)), ("__MACOSX/._plugin.json", "x"), (".DS_Store", "x")])
        XCTAssertEqual(try PluginPackage(zip: data).files.keys.sorted(), ["plugin.json"])
    }

    func testDeclaredMainMustExist() {
        XCTAssertThrowsError(try PluginPackage(zip: zip([("plugin.json", manifestWithMain)]))) {
            XCTAssertEqual($0 as? PluginInstallError, .manifest(.invalid("main")))
        }
    }

    func testNoManifest() {
        XCTAssertThrowsError(try PluginPackage(zip: zip([("main.js", "1")]))) { XCTAssertEqual($0 as? PluginInstallError, .noManifest) }
    }

    func testBadManifestIsReported() {
        XCTAssertThrowsError(try PluginPackage(zip: zip([("plugin.json", "{nope")]))) {
            XCTAssertEqual($0 as? PluginInstallError, .manifest(.notJSON))
        }
    }

    func testNotAZip() {
        XCTAssertThrowsError(try PluginPackage(zip: Data("hello".utf8))) { XCTAssertEqual($0 as? PluginInstallError, .notAnArchive) }
    }

    func testInstallWritesUnderId() throws {
        let dir = try tempDir()
        let data = zip([("plugin.json", String(decoding: manifest, as: UTF8.self)), ("sub/dir/a.json", "{}")])
        let id = try PluginInstaller.install(data, into: dir)
        XCTAssertEqual(id, "dev.example.zen")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("dev.example.zen/plugin.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("dev.example.zen/sub/dir/a.json").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["dev.example.zen"])   // nothing leaked beside it
    }

    func testInstallExistingThrowsUnlessReplace() throws {
        let dir = try tempDir()
        let data = zip([("plugin.json", String(decoding: manifest, as: UTF8.self))])
        _ = try PluginInstaller.install(data, into: dir)
        XCTAssertThrowsError(try PluginInstaller.install(data, into: dir)) { XCTAssertEqual($0 as? PluginInstallError, .exists("dev.example.zen")) }
        let newer = zip([("plugin.json", String(decoding: manifest, as: UTF8.self)), ("extra.js", "1")])
        XCTAssertNoThrow(try PluginInstaller.install(newer, into: dir, replace: true))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("dev.example.zen/extra.js").path))
    }

    func testFolderPackageReadsFiles() throws {
        let dir = try tempDir()
        try manifest.write(to: dir.appendingPathComponent("plugin.json"))
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("themes"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: dir.appendingPathComponent("themes/a.json"))
        let package = try PluginPackage(folder: dir)
        XCTAssertEqual(package.manifest.name, "Zen")
        XCTAssertNotNil(package.files["themes/a.json"])
    }

    func testFolderPackageSkipsSymlinks() throws {
        let dir = try tempDir()
        try manifest.write(to: dir.appendingPathComponent("plugin.json"))
        let secret = try tempDir().appendingPathComponent("secret.txt")
        try Data("secret".utf8).write(to: secret)
        try FileManager.default.createSymbolicLink(at: dir.appendingPathComponent("link.txt"), withDestinationURL: secret)
        XCTAssertNil(try PluginPackage(folder: dir).files["link.txt"])
    }

    func testIsSafe() {
        XCTAssertTrue(PluginPackage.isSafe(name: "a/b.js"))
        XCTAssertTrue(PluginPackage.isSafe(name: "themes/"))
        XCTAssertFalse(PluginPackage.isSafe(name: ""))
        XCTAssertFalse(PluginPackage.isSafe(name: "a/../b"))
        XCTAssertFalse(PluginPackage.isSafe(name: "a\0b"))
        XCTAssertFalse(PluginPackage.isSafe(name: String(repeating: "a", count: 201)))
    }
}

final class PluginConsentTests: XCTestCase {
    private func manifest(_ permissions: String, version: String = "1.0.0") throws -> PluginManifest {
        try PluginManifest.parse(Data(#"{"id":"a.b","name":"N","version":"\#(version)","apiVersion":1,"permissions":\#(permissions)}"#.utf8))
    }

    private func store(_ backing: Box = Box()) -> PluginConsentStore {
        PluginConsentStore(load: { backing.value }, save: { backing.value = $0 })
    }

    final class Box { var value: [String: String] = [:] }

    func testGrantThenGranted() throws {
        var s = store()
        let m = try manifest(#"["files:read"]"#)
        XCTAssertFalse(s.isGranted(m))
        s.grant(m)
        XCTAssertTrue(s.isGranted(m))
    }

    func testNoPermissionPluginStillNeedsAGrant() throws {
        XCTAssertFalse(store().isGranted(try manifest("[]")))
    }

    func testMorePermissionsInvalidatesConsent() throws {
        var s = store()
        s.grant(try manifest(#"["files:read"]"#))
        XCTAssertFalse(s.isGranted(try manifest(#"["files:read","process"]"#)))
    }

    func testSamePermissionsNewVersionAndOrderKeepConsent() throws {
        var s = store()
        s.grant(try manifest(#"["files:read","window"]"#))
        XCTAssertTrue(s.isGranted(try manifest(#"["window","files:read"]"#, version: "2.0.0")))
    }

    func testNewHostInvalidatesConsent() throws {
        var s = store()
        s.grant(try PluginManifest.parse(Data(#"{"id":"a.b","name":"N","version":"1","apiVersion":1,"permissions":["network"],"hosts":["a.com"]}"#.utf8)))
        XCTAssertFalse(s.isGranted(try PluginManifest.parse(Data(#"{"id":"a.b","name":"N","version":"1","apiVersion":1,"permissions":["network"],"hosts":["a.com","b.com"]}"#.utf8))))
    }

    func testRevoke() throws {
        var s = store()
        let m = try manifest("[]")
        s.grant(m)
        s.revoke(id: "a.b")
        XCTAssertFalse(s.isGranted(m))
    }

    func testPersistsThroughSaveAndLoad() throws {
        let box = Box()
        var s = store(box)
        let m = try manifest(#"["process"]"#)
        s.grant(m)
        XCTAssertTrue(store(box).isGranted(m))
    }
}

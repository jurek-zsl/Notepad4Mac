import XCTest
@testable import NotepadCore

final class PluginManifestTests: XCTestCase {
    private func parse(_ json: String, api: Int = 1) throws -> PluginManifest {
        try PluginManifest.parse(Data(json.utf8), supportedAPI: api)
    }

    private let minimal = #"{"id":"dev.example.zen","name":"Zen","version":"1.0.0","apiVersion":1}"#

    func testParsesMinimalManifest() throws {
        let m = try parse(minimal)
        XCTAssertEqual(m.id, "dev.example.zen")
        XCTAssertEqual(m.name, "Zen")
        XCTAssertEqual(m.version, "1.0.0")
        XCTAssertEqual(m.apiVersion, 1)
        XCTAssertTrue(m.permissions.isEmpty)
        XCTAssertEqual(m.activate, .startup)
        XCTAssertNil(m.main)
        XCTAssertFalse(m.tabs)
    }

    func testRejectsBadId() {
        for id in ["../x", "Has Space", "", "a/b", ".lead", "trail.", "a..b"] {
            let json = #"{"id":"\#(id)","name":"Z","version":"1","apiVersion":1}"#
            XCTAssertThrowsError(try parse(json), id) { XCTAssertEqual($0 as? ManifestError, .invalid("id"), id) }
        }
    }

    func testRejectsEmptyAndNonObject() {
        XCTAssertThrowsError(try PluginManifest.parse(Data())) { XCTAssertEqual($0 as? ManifestError, .notJSON) }
        XCTAssertThrowsError(try parse("{nope")) { XCTAssertEqual($0 as? ManifestError, .notJSON) }
        XCTAssertThrowsError(try parse("[]")) { XCTAssertEqual($0 as? ManifestError, .notObject) }
        XCTAssertThrowsError(try parse("42")) { XCTAssertEqual($0 as? ManifestError, .notObject) }
    }

    func testRejectsOversize() {
        let big = Data(repeating: 0x20, count: PluginManifest.maxBytes + 1)
        XCTAssertThrowsError(try PluginManifest.parse(big)) { XCTAssertEqual($0 as? ManifestError, .tooLarge) }
    }

    func testMissingFields() {
        XCTAssertThrowsError(try parse(#"{"name":"Z","version":"1","apiVersion":1}"#)) { XCTAssertEqual($0 as? ManifestError, .missing("id")) }
        XCTAssertThrowsError(try parse(#"{"id":"a","version":"1","apiVersion":1}"#)) { XCTAssertEqual($0 as? ManifestError, .missing("name")) }
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","apiVersion":1}"#)) { XCTAssertEqual($0 as? ManifestError, .missing("version")) }
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","version":"1"}"#)) { XCTAssertEqual($0 as? ManifestError, .missing("apiVersion")) }
    }

    func testWrongTypes() {
        XCTAssertThrowsError(try parse(#"{"id":5,"name":"Z","version":"1","apiVersion":1}"#)) { XCTAssertEqual($0 as? ManifestError, .invalid("id")) }
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":"1"}"#)) { XCTAssertEqual($0 as? ManifestError, .invalid("apiVersion")) }
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":1,"main":"../x.js"}"#)) { XCTAssertEqual($0 as? ManifestError, .invalid("main")) }
    }

    func testRejectsNewerAPI() {
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":2}"#)) {
            XCTAssertEqual($0 as? ManifestError, .unsupportedAPI(2))
        }
    }

    func testUnknownPermissionIsInvalid() {
        let json = #"{"id":"a","name":"Z","version":"1","apiVersion":1,"permissions":["teleport"]}"#
        XCTAssertThrowsError(try parse(json)) { XCTAssertEqual($0 as? ManifestError, .invalid("permissions")) }
    }

    func testParsesPermissionsAndActivation() throws {
        let m = try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":1,"permissions":["window","files:read","keys:override"],"activate":"onLanguage:swift","main":"main.js","tabs":true}"#)
        XCTAssertEqual(m.permissions, [.window, .filesRead, .keysOverride])
        XCTAssertEqual(m.activate, .onLanguage("swift"))
        XCTAssertEqual(m.main, "main.js")
        XCTAssertTrue(m.tabs)
        XCTAssertThrowsError(try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":1,"activate":"sometimes"}"#)) {
            XCTAssertEqual($0 as? ManifestError, .invalid("activate"))
        }
    }

    func testParsesContributions() throws {
        let json = """
        {"id":"dev.example.zen","name":"Zen","version":"1.0.0","apiVersion":1,
         "contributes":{
          "commands":[{"id":"zen.toggle","title":"Toggle Zen Mode"}],
          "keybindings":[{"command":"zen.toggle","key":"cmd+shift+z","when":"editorFocus"}],
          "menus":{"View":[{"command":"zen.toggle"}],"hide":["pageSetup"]},
          "statusItems":[{"id":"zen.words","align":"left"},{"id":"zen.other"}],
          "settings":{"zen.width":{"type":"number","default":680,"label":"Column width"}},
          "themes":[{"id":"zen-paper","label":"Zen Paper","file":"themes/paper.json"}]
         }}
        """
        let c = try parse(json).contributes
        XCTAssertEqual(c.commands, [CommandSpec(id: "zen.toggle", title: "Toggle Zen Mode")])
        XCTAssertEqual(c.keybindings, [KeybindingSpec(command: "zen.toggle", key: "cmd+shift+z", when: "editorFocus")])
        XCTAssertEqual(c.menus["View"], [MenuItemSpec(command: "zen.toggle", separatorBefore: false)])
        XCTAssertEqual(c.hideMenuItems, ["pageSetup"])
        XCTAssertEqual(c.statusItems, [StatusItemSpec(id: "zen.words", align: .left), StatusItemSpec(id: "zen.other", align: .right)])
        XCTAssertEqual(c.settings["zen.width"], SettingSpec(type: "number", defaultValue: .number(680), label: "Column width"))
        XCTAssertNotNil(c.raw["themes"])   // later steps read themes from the raw contributions
    }

    func testUnknownContributeKeysIgnored() throws {
        let m = try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":1,"contributes":{"somethingNew":{"x":1}}}"#)
        XCTAssertTrue(m.contributes.commands.isEmpty)
        XCTAssertNotNil(m.contributes.raw["somethingNew"])
    }

    func testDuplicateCommandIdsRejected() {
        let json = #"{"id":"a","name":"Z","version":"1","apiVersion":1,"contributes":{"commands":[{"id":"x","title":"A"},{"id":"x","title":"B"}]}}"#
        XCTAssertThrowsError(try parse(json)) { XCTAssertEqual($0 as? ManifestError, .invalid("contributes.commands")) }
    }

    func testHostsParsedAndMatched() throws {
        let m = try parse(#"{"id":"a","name":"Z","version":"1","apiVersion":1,"permissions":["network"],"hosts":["Example.com","*.cdn.example.org"]}"#)
        XCTAssertEqual(m.hosts, ["example.com", "*.cdn.example.org"])
        XCTAssertTrue(m.allows(host: "EXAMPLE.com"))
        XCTAssertTrue(m.allows(host: "a.cdn.example.org"))
        XCTAssertFalse(m.allows(host: "cdn.example.org"))      // the wildcard needs a subdomain
        XCTAssertFalse(m.allows(host: "evilexample.com"))
        XCTAssertFalse(m.allows(host: "example.com.evil.net"))
    }

    func testBadHostsRejected() {
        for host in ["localhost", "a b.com", "http://x.com", "x.com/path", ".x.com"] {
            let json = #"{"id":"a","name":"Z","version":"1","apiVersion":1,"hosts":["\#(host)"]}"#
            XCTAssertThrowsError(try parse(json), host) { XCTAssertEqual($0 as? ManifestError, .invalid("hosts"), host) }
        }
    }

    func testPermissionSummariesAreNonEmpty() {
        for p in PluginPermission.allCases { XCTAssertFalse(p.summary.isEmpty) }
    }

    func testFileScopeDefaultsToAnyAndWorkspaceIsRead() throws {
        let any = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"permissions":["files:read"]}"#.utf8))
        XCTAssertEqual(any.fileScope, .any)
        let ws = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"permissions":["files:read"],"fileScope":"workspace"}"#.utf8))
        XCTAssertEqual(ws.fileScope, .workspace)
        XCTAssertThrowsError(try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"fileScope":"home"}"#.utf8)))
        XCTAssertThrowsError(try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"fileScope":true}"#.utf8)))
    }

    func testWidenedFileScopeNeedsNewConsent() throws {
        let narrow = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"permissions":["files:read"],"fileScope":"workspace"}"#.utf8))
        let wide = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"2","apiVersion":1,"permissions":["files:read"]}"#.utf8))
        XCTAssertNotEqual(narrow.permissionFingerprint, wide.permissionFingerprint)
        let same = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"3","apiVersion":1,"permissions":["files:read"],"fileScope":"workspace"}"#.utf8))
        XCTAssertEqual(narrow.permissionFingerprint, same.permissionFingerprint)
    }

    func testPermissionSummariesSayWhichFilesAWorkspacePluginCanTouch() throws {
        let ws = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"permissions":["files:read","files:write","process"],"fileScope":"workspace"}"#.utf8))
        XCTAssertEqual(ws.permissionSummaries[0], "Read files and folders in the folders you open for it")
        XCTAssertEqual(ws.permissionSummaries[1], "Create, change and delete files and folders in the folders you open for it")
        XCTAssertEqual(ws.permissionSummaries[2], "Run programs on this Mac")
        let any = try PluginManifest.parse(Data(#"{"id":"dev.t.a","name":"A","version":"1","apiVersion":1,"permissions":["files:read"]}"#.utf8))
        XCTAssertEqual(any.permissionSummaries, ["Read files and folders"])
    }
}

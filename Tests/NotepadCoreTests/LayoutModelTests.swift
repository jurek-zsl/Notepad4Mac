import WebKit
import XCTest
@testable import NotepadCore

final class LayoutModelTests: XCTestCase {
    private func json(_ text: String) throws -> JSONValue {
        JSONValue(any: try JSONSerialization.jsonObject(with: Data(text.utf8)))
    }

    func testParseViewTree() throws {
        let view = try ViewNode.parse(try json("""
        {"type":"stack","axis":"vertical","spacing":6,"children":[
          {"type":"text","text":"Files","style":"title"},
          {"type":"input","id":"q","placeholder":"Search","text":"abc"},
          {"type":"button","id":"go","title":"Go"},
          {"type":"separator"},
          {"type":"progress","value":0.25},
          {"type":"progress"},
          {"type":"image","src":"icons/a.png"},
          {"type":"list","id":"l","rows":[{"id":"r1","title":"One","subtitle":"first","icon":"doc","badge":"2"},{"id":"r2","title":"Two"}]},
          {"type":"scroll","child":{"type":"tree","id":"t","nodes":[
             {"id":"a","title":"src","expanded":true,"children":[{"id":"a1","title":"main.swift"}]},
             {"id":"b","title":"lazy","expandable":true}]}},
          {"type":"tabs","id":"tb","selected":"x","tabs":[{"id":"x","title":"X","view":{"type":"text","text":"x"}}]},
          {"type":"split","axis":"horizontal","children":[{"type":"text","text":"a"},{"type":"text","text":"b"}]},
          {"type":"html","html":"<p>hi</p>"}
        ]}
        """))
        guard case let .stack(axis, children, spacing) = view else { return XCTFail("root is a stack") }
        XCTAssertEqual(axis, .vertical)
        XCTAssertEqual(spacing, 6)
        XCTAssertEqual(children.count, 12)
        XCTAssertEqual(children[0], .text("Files", style: .title))
        XCTAssertEqual(children[1], .input(id: "q", placeholder: "Search", text: "abc"))
        XCTAssertEqual(children[2], .button(id: "go", title: "Go"))
        XCTAssertEqual(children[3], .separator)
        XCTAssertEqual(children[4], .progress(0.25))
        XCTAssertEqual(children[5], .progress(nil))
        XCTAssertEqual(children[6], .image("icons/a.png"))
        XCTAssertEqual(children[7], .list(id: "l", rows: [RowSpec(id: "r1", title: "One", subtitle: "first", icon: "doc", badge: "2"), RowSpec(id: "r2", title: "Two")]))
        guard case let .scroll(inner) = children[8], case let .tree(id, nodes) = inner else { return XCTFail("scroll holds a tree") }
        XCTAssertEqual(id, "t")
        XCTAssertEqual(nodes[0].children.map(\.title), ["main.swift"])
        XCTAssertTrue(nodes[0].expanded)
        XCTAssertTrue(nodes[1].expandable)
        guard case let .tabs(tabsID, tabs, selected) = children[9] else { return XCTFail("tabs") }
        XCTAssertEqual(tabsID, "tb"); XCTAssertEqual(selected, "x"); XCTAssertEqual(tabs[0].title, "X")
        guard case .split(.horizontal, let parts) = children[10] else { return XCTFail("split") }
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(children[11], .html("<p>hi</p>"))
    }

    func testUnknownNodeTypeIsError() throws {
        XCTAssertThrowsError(try ViewNode.parse(try json(#"{"type":"carousel"}"#))) { XCTAssertEqual($0 as? ViewError, .unknownType("carousel")) }
        XCTAssertThrowsError(try ViewNode.parse(try json(#"{"text":"no type"}"#))) { XCTAssertEqual($0 as? ViewError, .missing("type")) }
        XCTAssertThrowsError(try ViewNode.parse(try json(#"{"type":"button","title":"x"}"#))) { XCTAssertEqual($0 as? ViewError, .missing("id")) }
        XCTAssertThrowsError(try ViewNode.parse(try json(#"{"type":"stack","children":[{"type":"text"}]}"#))) { XCTAssertEqual($0 as? ViewError, .missing("text")) }
        XCTAssertThrowsError(try ViewNode.parse(.string("x"))) { XCTAssertEqual($0 as? ViewError, .invalid("view")) }
    }

    func testRejectsTooDeep() throws {
        var text = #"{"type":"separator"}"#
        for _ in 0..<30 { text = #"{"type":"scroll","child":"# + text + "}" }
        XCTAssertThrowsError(try ViewNode.parse(try json(text))) { XCTAssertEqual($0 as? ViewError, .tooDeep) }
        var ok = #"{"type":"separator"}"#
        for _ in 0..<20 { ok = #"{"type":"scroll","child":"# + ok + "}" }
        XCTAssertNoThrow(try ViewNode.parse(try json(ok)))
    }

    func testRejectsTooManyNodes() throws {
        let rows = (0..<5001).map { #"{"id":"r\#($0)","title":"t"}"# }.joined(separator: ",")
        XCTAssertThrowsError(try ViewNode.parse(try json(#"{"type":"list","id":"l","rows":["# + rows + "]}"))) { XCTAssertEqual($0 as? ViewError, .tooMany) }
        let fine = (0..<1000).map { #"{"id":"r\#($0)","title":"t"}"# }.joined(separator: ",")
        XCTAssertNoThrow(try ViewNode.parse(try json(#"{"type":"list","id":"l","rows":["# + fine + "]}")))
    }

    func testContainsHTMLFindsNestedWebViews() throws {
        XCTAssertFalse(try ViewNode.parse(try json(#"{"type":"text","text":"x"}"#)).containsHTML)
        XCTAssertTrue(try ViewNode.parse(try json(#"{"type":"tabs","id":"t","tabs":[{"id":"a","title":"A","view":{"type":"scroll","child":{"type":"html","html":"<b>x</b>"}}}]}"#)).containsHTML)
    }

    func testDiffIsEmptyWhenEqualAndReplaceWhenNot() {
        let a = ViewNode.text("a", style: .body), b = ViewNode.text("b", style: .body)
        XCTAssertEqual(a.diff(a), [])
        XCTAssertEqual(a.diff(b), [.replace(b)])
    }

    func testPanelSpecParse() throws {
        let p = try PanelSpec.parse(pluginID: "dev.x", try json(#"{"id":"files","title":"Explorer","region":"left","icon":"folder","view":{"type":"text","text":"hi"}}"#))
        XCTAssertEqual(p.id, "files"); XCTAssertEqual(p.pluginID, "dev.x"); XCTAssertEqual(p.region, .left); XCTAssertEqual(p.icon, "folder")
        XCTAssertThrowsError(try PanelSpec.parse(pluginID: "dev.x", try json(#"{"id":"a","title":"A","region":"middle","view":{"type":"separator"}}"#))) { XCTAssertEqual($0 as? ViewError, .invalid("region")) }
        XCTAssertThrowsError(try PanelSpec.parse(pluginID: "dev.x", try json(#"{"title":"A","region":"left","view":{"type":"separator"}}"#))) { XCTAssertEqual($0 as? ViewError, .missing("id")) }
        XCTAssertThrowsError(try PanelSpec.parse(pluginID: "dev.x", try json(#"{"id":"a","title":"A","region":"left"}"#))) { XCTAssertEqual($0 as? ViewError, .missing("view")) }
    }

    func testPanelsGroupedByRegion() throws {
        func panel(_ plugin: String, _ id: String, _ region: Region) -> PanelSpec { PanelSpec(id: id, pluginID: plugin, title: id, region: region, icon: nil, view: .separator) }
        var model = LayoutModel()
        model.upsert(panel("a", "explorer", .left))
        model.upsert(panel("a", "search", .left))
        model.upsert(panel("b", "output", .bottom))
        XCTAssertEqual(model.panels(in: .left).map(\.id), ["explorer", "search"])
        XCTAssertEqual(model.panels(in: .bottom).map(\.id), ["output"])
        XCTAssertTrue(model.panels(in: .right).isEmpty)
        // Same plugin and id replaces in place; the same id from another plugin is a different panel.
        model.upsert(PanelSpec(id: "explorer", pluginID: "a", title: "Renamed", region: .left, icon: nil, view: .separator))
        model.upsert(panel("b", "explorer", .right))
        XCTAssertEqual(model.panels(in: .left).map(\.title), ["Renamed", "search"])
        XCTAssertEqual(model.panels(in: .right).map(\.pluginID), ["b"])
        model.remove(pluginID: "a", id: "search")
        XCTAssertEqual(model.panels(in: .left).count, 1)
        model.removeAll(pluginID: "a")
        XCTAssertEqual(model.panels.map(\.pluginID), ["b", "b"])
    }

    func testRegionVisibilityDefaultsToShown() {
        var model = LayoutModel()
        XCTAssertTrue(model.isVisible(.left))
        model.setVisible(.left, false)
        XCTAssertFalse(model.isVisible(.left))
        XCTAssertTrue(model.isVisible(.bottom))
        model.setVisible(.left, true)
        XCTAssertTrue(model.isVisible(.left))
    }

    func testSymbolNamesWithDotsAreNotMistakenForFiles() {
        XCTAssertFalse(PanelIconName.isFilePath("doc.text"))
        XCTAssertFalse(PanelIconName.isFilePath("doc.on.doc"))
        XCTAssertFalse(PanelIconName.isFilePath("folder"))
        XCTAssertTrue(PanelIconName.isFilePath("icons/a.png"))
        XCTAssertTrue(PanelIconName.isFilePath("a.PNG"))
        XCTAssertTrue(PanelIconName.isFilePath("../x"))
    }

    /// WebKit refused the first version of these rules, and a web view without rules shows nothing at all.
    @MainActor func testWebKitAcceptsTheNoNetworkRules() async throws {
        let list = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "Notepad4Mac.tests.noNetwork", encodedContentRuleList: ViewNode.noNetworkRules)
        XCTAssertNotNil(list)
        try await WKContentRuleListStore.default().removeContentRuleList(forIdentifier: "Notepad4Mac.tests.noNetwork")
    }

    func testShapeIgnoresOnlyWhatPagesShow() throws {
        func view(_ html: String, _ button: String = "Go", place: String = "a") throws -> ViewNode {
            try ViewNode.parse(try json(#"{"type":"stack","children":[{"type":"button","id":"b","title":"\#(button)"},{"type":"html","id":"page","html":"\#(html)","place":"\#(place)"}]}"#))
        }
        XCTAssertEqual(try view("one").shape, try view("two", place: "b").shape)
        XCTAssertNotEqual(try view("one").shape, try view("one", "Stop").shape)
        XCTAssertEqual(try view("one").pages.map(\.html), ["one"])
        XCTAssertEqual(try view("one").pages.map(\.place), ["a"])
    }

    func testRegionSizes() {
        var layout = LayoutModel()
        layout.setSize(.right, 0.5, pluginID: "a"); layout.setSize(.top, 62, pluginID: "a"); layout.setSize(.left, 0.001, pluginID: "b"); layout.setSize(.bottom, 3, pluginID: "b")
        XCTAssertEqual(layout.sizes, [.right: 0.5, .top: 62, .left: 0.1, .bottom: 40])
        layout.setSize(.top, nil, pluginID: "a")
        layout.removeAll(pluginID: "b")
        XCTAssertEqual(layout.sizes, [.right: 0.5])
    }
}

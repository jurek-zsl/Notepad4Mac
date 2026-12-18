import Foundation
import Testing
@testable import NotepadCore

@Suite struct TabStoreTests {
    let fmt = TextFormat.newFile
    func url(_ n: String) -> URL { URL(fileURLWithPath: "/tmp/\(n)") }

    @Test func startsWithOneUntitledSelectedTab() {
        let s = TabStore()
        #expect(s.tabs.count == 1)
        #expect(s.tabs[0].title == "Untitled")
        #expect(s.selectedID == s.tabs[0].id)
    }

    @Test func newTabIsAppendedAndSelected() {
        let s = TabStore()
        let id = s.newTab()
        #expect(s.tabs.count == 2)
        #expect(s.tabs.last?.id == id)
        #expect(s.selectedID == id)
    }

    @Test func openReusesUntouchedUntitledOnlyTab() {
        let s = TabStore()
        let first = s.tabs[0].id
        #expect(s.open(url: url("a.txt"), format: fmt) == .reusedEmpty(first))
        #expect(s.tabs.count == 1)
        #expect(s.tabs[0].url == url("a.txt"))
    }

    @Test func openDoesNotReuseDirtyOrNonOnlyTab() {
        let dirty = TabStore()
        dirty.update(dirty.tabs[0].id) { $0.isDirty = true }
        if case .created = dirty.open(url: url("a.txt"), format: fmt) {} else { Issue.record("expected .created for dirty tab") }
        #expect(dirty.tabs.count == 2)

        let two = TabStore()
        two.newTab()
        if case .created = two.open(url: url("b.txt"), format: fmt) {} else { Issue.record("expected .created with two tabs") }
        #expect(two.tabs.count == 3)
    }

    @Test func openingSameURLSelectsExisting() {
        let s = TabStore()
        _ = s.open(url: url("a.txt"), format: fmt)
        let a = s.tabs[0].id
        s.newTab()
        #expect(s.open(url: url("a.txt"), format: fmt) == .selectedExisting(a))
        #expect(s.tabs.count == 2)
        #expect(s.selectedID == a)
    }

    @Test func closingSelectedSelectsRightNeighbourElseLeft() {
        let s = TabStore()
        let a = s.tabs[0].id, b = s.newTab(), c = s.newTab()
        s.select(b)
        #expect(s.close(b) == .closed(newSelection: c))
        #expect(s.close(c) == .closed(newSelection: a))
        #expect(s.selectedID == a)
    }

    @Test func closingUnselectedKeepsSelection() {
        let s = TabStore()
        let a = s.tabs[0].id, b = s.newTab()
        #expect(s.close(a) == .closed(newSelection: b))
        #expect(s.selectedID == b)
    }

    @Test func closingLastTabReturnsLastTabClosed() {
        let s = TabStore()
        #expect(s.close(s.tabs[0].id) == .lastTabClosed)
    }

    @Test func moveReorders() {
        let s = TabStore()
        let a = s.tabs[0].id, b = s.newTab(), c = s.newTab()
        s.move(a, toIndex: 2)
        #expect(s.tabs.map(\.id) == [b, c, a])
        s.move(a, toIndex: 0)
        #expect(s.tabs.map(\.id) == [a, b, c])
    }

    @Test func selectNextWrapsAndSelectNumberNineIsLast() {
        let s = TabStore()
        let a = s.tabs[0].id, b = s.newTab(), c = s.newTab()
        s.select(c); s.selectNext(); #expect(s.selectedID == a)
        s.selectPrevious(); #expect(s.selectedID == c)
        s.select(number: 2); #expect(s.selectedID == b)
        s.select(number: 9); #expect(s.selectedID == c)
        s.select(number: 8); #expect(s.selectedID == c)   // out of range: unchanged
    }

    @Test func titleIsFileNameOrUntitled() {
        let s = TabStore()
        #expect(s.tabs[0].title == "Untitled")
        _ = s.open(url: url("notes.md"), format: fmt)
        #expect(s.tabs[0].title == "notes.md")
    }

    @Test func openingASecondFileAddsATabAndASavedOrDirtyFirstOneIsKept() {
        let s = TabStore()
        _ = s.open(url: url("a.txt"), format: fmt)
        #expect(s.open(url: url("b.txt"), format: fmt) != .selectedExisting(s.tabs[0].id))
        #expect(s.tabs.map(\.title) == ["a.txt", "b.txt"])
        #expect(s.selectedID == s.tabs[1].id)
        if case .selectedExisting(let id) = s.open(url: url("a.txt"), format: fmt) { #expect(id == s.tabs[0].id) } else { Issue.record("a file already open is selected, not opened twice") }
        #expect(s.tabs.count == 2)
    }
}

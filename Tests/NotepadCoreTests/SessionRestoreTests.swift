import Testing
@testable import NotepadCore

@Suite struct SessionRestoreTests {
    private let everything: (String) -> Bool = { _ in true }

    @Test func savedFilesComeBackInTheirOldOrder() {
        #expect(SessionRestore.pathsToReopen(saved: ["/a.txt", "/b.txt", "/c.txt"], alreadyOpen: [], exists: everything) == ["/a.txt", "/b.txt", "/c.txt"])
    }

    @Test func filesThatNoLongerExistAreSkipped() {
        let exists: (String) -> Bool = { $0 != "/gone.txt" }
        #expect(SessionRestore.pathsToReopen(saved: ["/a.txt", "/gone.txt", "/b.txt"], alreadyOpen: [], exists: exists) == ["/a.txt", "/b.txt"])
    }

    @Test func aFileListedTwiceOpensOnce() {
        #expect(SessionRestore.pathsToReopen(saved: ["/a.txt", "/b.txt", "/a.txt"], alreadyOpen: [], exists: everything) == ["/a.txt", "/b.txt"])
    }

    @Test func filesAlreadyShownAreLeftAlone() {
        #expect(SessionRestore.pathsToReopen(saved: ["/a.txt", "/b.txt"], alreadyOpen: ["/a.txt"], exists: everything) == ["/b.txt"])
    }

    @Test func differentSpellingsOfTheSamePathCountAsOne() {
        #expect(SessionRestore.pathsToReopen(saved: ["/x/../a.txt", "/a.txt", "/./b.txt"], alreadyOpen: [], exists: everything) == ["/a.txt", "/b.txt"])
        #expect(SessionRestore.pathsToReopen(saved: ["/a.txt"], alreadyOpen: ["/x/../a.txt"], exists: everything).isEmpty)
    }

    @Test func relativeAndEmptyEntriesAreIgnoredBecauseTheyCouldMeanAnything() {
        #expect(SessionRestore.pathsToReopen(saved: ["a.txt", "", "~/b.txt", "/c.txt"], alreadyOpen: [], exists: everything) == ["/c.txt"])
    }

    @Test func aHugeSessionIsCapped() {
        let saved = (0..<100).map { "/file\($0).txt" }
        let paths = SessionRestore.pathsToReopen(saved: saved, alreadyOpen: [], exists: everything)
        #expect(paths.count == SessionRestore.maxWindows)
        #expect(paths.first == "/file0.txt")
    }

    @Test func missingFilesDoNotUseUpTheCap() {
        let saved = (0..<100).map { "/file\($0).txt" }
        let paths = SessionRestore.pathsToReopen(saved: saved, alreadyOpen: [], exists: { Int($0.dropFirst(5).dropLast(4))! >= 90 })
        #expect(paths.count == 10)
    }

    // MARK: windows with several documents

    @Test func sessionRoundTripsMultipleDocuments() {
        let saved = [["/a.txt", "/b.txt", "/c.txt"], ["/d.txt"]]
        let stored = SessionRestore.windows(fromStored: saved)
        #expect(stored == saved)
        #expect(SessionRestore.windowsToReopen(saved: stored, alreadyOpen: [], exists: everything) == saved)
    }

    @Test func missingDuplicateAndOpenFilesDropOutOfWindowsAndEmptyWindowsVanish() {
        let exists: (String) -> Bool = { $0 != "/gone.txt" }
        let saved = [["/a.txt", "/gone.txt", "/a.txt"], ["/gone.txt"], ["/b.txt", "/x/../a.txt", "/open.txt"]]
        #expect(SessionRestore.windowsToReopen(saved: saved, alreadyOpen: ["/open.txt"], exists: exists) == [["/a.txt"], ["/b.txt"]])
    }

    @Test func oldFlatSessionStillRestoresOneFilePerWindow() {
        let flat: [String] = ["/a.txt", "/b.txt"]
        #expect(SessionRestore.windows(fromStored: flat) == [["/a.txt"], ["/b.txt"]])
        #expect(SessionRestore.windows(fromStored: nil).isEmpty)
        #expect(SessionRestore.windows(fromStored: 42).isEmpty)
        #expect(SessionRestore.windows(fromStored: ["/a.txt", 5] as [Any]).isEmpty, "a list with something else in it is not trusted")
        #expect(SessionRestore.windows(fromStored: [["/a.txt"], [7]] as [Any]) == [["/a.txt"]])
    }

    @Test func aHugeSavedSessionIsBounded() {
        let many = (0..<500).map { "/f\($0).txt" }
        let windows = SessionRestore.windowsToReopen(saved: [many], alreadyOpen: [], exists: everything)
        #expect(windows.count == 1 && windows[0].count == SessionRestore.maxDocumentsPerWindow)
        let wide = many.map { [$0] }
        #expect(SessionRestore.windowsToReopen(saved: wide, alreadyOpen: [], exists: everything).count == SessionRestore.maxWindows)
    }
}

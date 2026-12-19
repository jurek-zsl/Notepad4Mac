import Foundation
import Testing
@testable import NotepadCore

@Suite struct LinkFinderTests {
    private func found(_ text: String) -> [String] {
        let ns = text as NSString
        return LinkFinder.links(in: text, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
    }

    @Test func findsWebAddresses() {
        #expect(found("see https://example.com/a?b=1#c now") == ["https://example.com/a?b=1#c"])
        #expect(found("http://example.org and ftp://files.example.net/x") == ["http://example.org", "ftp://files.example.net/x"])
        #expect(found("visit www.example.com today") == ["www.example.com"])
    }

    @Test func findsEmailAndMailtoAddresses() {
        #expect(found("write to jane@example.com please") == ["jane@example.com"])
        #expect(found("mailto:jane@example.com") == ["mailto:jane@example.com"])
    }

    @Test func fileNamesAndCodeAreNotLinks() {
        #expect(found("open main.py and README.md then run build.sh").isEmpty)
        #expect(found("let x = a.b.c(d)").isEmpty)
    }

    @Test func onlySafeSchemesAreOpenable() {
        for ok in ["http://a.com", "https://a.com", "mailto:a@b.com", "ftp://a.com"] { #expect(LinkFinder.isOpenable(URL(string: ok)!), "\(ok)") }
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "x-apple.systempreferences:", "tel:123", "data:text/html,hi", "ssh://host"] {
            #expect(!LinkFinder.isOpenable(URL(string: bad)!), "\(bad)")
        }
    }

    @Test func fileAndScriptSchemesAreNeverReported() {
        #expect(found("file:///etc/passwd and javascript:alert(1)").isEmpty)
    }

    @Test func searchesOnlyTheGivenRange() {
        let text = "https://one.example and https://two.example"
        let ns = text as NSString
        let second = ns.range(of: "https://two.example")
        let links = LinkFinder.links(in: text, range: second)
        #expect(links.map { ns.substring(with: $0.range) } == ["https://two.example"])
        #expect(links[0].range == second)
    }

    @Test func rangesAreInUTF16UnitsAfterEmoji() {
        let text = "🙂 https://example.com"
        let links = LinkFinder.links(in: text, range: NSRange(location: 0, length: (text as NSString).length))
        #expect(links.first?.range == NSRange(location: 3, length: 19))
    }

    @Test func trailingPunctuationIsNotPartOfTheLink() {
        #expect(found("(see https://example.com/page).") == ["https://example.com/page"])
        #expect(found("go to https://example.com, then") == ["https://example.com"])
    }
}

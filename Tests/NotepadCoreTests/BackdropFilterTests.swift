import Testing
@testable import NotepadCore

/// A tiny RGBA canvas for the tests: opaque black unless painted.
private struct Canvas {
    let w, h: Int
    var px: [UInt8]
    init(_ w: Int, _ h: Int, fill: (UInt8, UInt8, UInt8) = (0, 0, 0)) {
        self.w = w; self.h = h
        px = (0..<(w * h)).flatMap { _ in [fill.0, fill.1, fill.2, 255] }
    }
    mutating func paint(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ c: (UInt8, UInt8, UInt8)) {
        for yy in y..<(y + rh) { for xx in x..<(x + rw) { let i = (yy * w + xx) * 4; px[i] = c.0; px[i + 1] = c.1; px[i + 2] = c.2 } }
    }
    func alpha(_ out: [UInt8], _ x: Int, _ y: Int) -> UInt8 { out[(y * w + x) * 4 + 3] }
    func filtered() -> [UInt8] { BackdropFilter.apply(rgba: px, width: w, height: h) }
}

@Suite struct BackdropFilterTests {
    private let yellow: (UInt8, UInt8, UInt8) = (240, 220, 40)
    private let grey: (UInt8, UInt8, UInt8) = (90, 90, 90)

    @Test func allBlackBecomesFullyTransparent() {
        let c = Canvas(20, 20)
        let out = c.filtered()
        #expect(stride(from: 3, to: out.count, by: 4).allSatisfy { out[$0] == 0 })
    }

    @Test func aThickColouredShapeStaysOpaqueAndItsSurroundingsDoNot() {
        var c = Canvas(40, 40)
        c.paint(10, 10, 16, 16, yellow)
        let out = c.filtered()
        #expect(c.alpha(out, 18, 18) == 255)
        #expect(c.alpha(out, 2, 2) == 0 && c.alpha(out, 35, 35) == 0)
    }

    @Test func thinLinesAreRemoved() {
        var c = Canvas(40, 40)
        c.paint(0, 10, 40, 1, grey)     // 1 px horizontal rule
        c.paint(20, 0, 2, 40, grey)     // 2 px vertical rule
        let out = c.filtered()
        #expect(stride(from: 3, to: out.count, by: 4).allSatisfy { out[$0] == 0 })
    }

    @Test func aBandAsWideAsTheKernelSurvives() {
        var c = Canvas(40, 40)
        c.paint(0, 10, 40, 5, grey)
        #expect(c.alpha(c.filtered(), 20, 12) == 255)
        var thin = Canvas(40, 40)
        thin.paint(0, 10, 40, 4, grey)
        #expect(thin.alpha(thin.filtered(), 20, 12) == 0)
    }

    @Test func smallDarkHolesInsideAShapeAreFilled() {
        var c = Canvas(40, 40)
        c.paint(5, 5, 30, 30, yellow)
        c.paint(18, 18, 2, 2, (0, 0, 0))   // an eye
        #expect(c.alpha(c.filtered(), 18, 18) == 255)
    }

    @Test func aBigDarkRectangleInsideAShapeStaysTransparent() {
        var c = Canvas(60, 60)
        c.paint(2, 2, 56, 56, yellow)
        c.paint(15, 15, 30, 30, (0, 0, 0))   // a slot the player draws its display in
        #expect(c.alpha(c.filtered(), 30, 30) == 0)
    }

    @Test func shapesTouchingTheBorderAreNotEatenAway() {
        var c = Canvas(30, 30)
        c.paint(0, 0, 14, 14, yellow)
        let out = c.filtered()
        #expect(c.alpha(out, 0, 0) == 255 && c.alpha(out, 13, 13) == 255)
    }

    @Test func colourIsKeptAndOnlyAlphaChanges() {
        var c = Canvas(40, 40)
        c.paint(10, 10, 16, 16, yellow)
        let out = c.filtered()
        let i = (18 * 40 + 18) * 4
        #expect(Array(out[i..<(i + 3)]) == [240, 220, 40])
        #expect(out.count == c.px.count)
    }

    @Test func nonDarkArtIsLeftWhole() {
        let c = Canvas(20, 20, fill: (60, 120, 60))
        #expect(stride(from: 3, to: c.filtered().count, by: 4).allSatisfy { c.filtered()[$0] == 255 })
    }

    @Test func tinyFloatingIslandsAreRemovedButRealShapesStay() {
        var c = Canvas(80, 40)
        c.paint(5, 5, 8, 8, yellow)       // a stray 64 px fleck (an ear tip with its body cut away)
        c.paint(30, 5, 20, 20, yellow)    // a real shape
        let out = c.filtered()
        #expect(c.alpha(out, 8, 8) == 0)
        #expect(c.alpha(out, 40, 15) == 255)
    }

    @Test func aWrongSizedBufferIsReturnedUntouched() {
        let bytes: [UInt8] = [1, 2, 3, 4, 5, 6, 7, 8]
        #expect(BackdropFilter.apply(rgba: bytes, width: 5, height: 5) == bytes)
    }
}

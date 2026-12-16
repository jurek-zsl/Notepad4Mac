import Testing
@testable import NotepadCore

@Suite struct ArtPlacementTests {
    private func place(_ slot: ArtCorner, _ ini: String = "", sprite: (Int, Int) = (40, 30), area: (Int, Int) = (400, 300)) -> ArtFrame? {
        ArtPlacement(slot: slot, ini: SkinIni(text: ini)).frame(spriteWidth: sprite.0, spriteHeight: sprite.1, areaWidth: area.0, areaHeight: area.1)
    }

    @Test func withoutSettingsTheCornersKeepTheirEightPointMargin() {
        #expect(place(.topLeft) == ArtFrame(x: 8, y: 8, width: 40, height: 30))
        #expect(place(.topRight) == ArtFrame(x: 352, y: 8, width: 40, height: 30))
        #expect(place(.bottomLeft) == ArtFrame(x: 8, y: 262, width: 40, height: 30))
        #expect(place(.bottomRight) == ArtFrame(x: 352, y: 262, width: 40, height: 30))
        #expect(place(.center) == ArtFrame(x: 180, y: 135, width: 40, height: 30))
    }

    @Test func anyOfTheNineAnchorsCanBeChosen() {
        #expect(place(.topRight, "ArtTopRight.Anchor=center") == ArtFrame(x: 180, y: 135, width: 40, height: 30))
        #expect(place(.topLeft, "ArtTopLeft.Anchor=bottom-center") == ArtFrame(x: 180, y: 262, width: 40, height: 30))
        #expect(place(.topLeft, "ArtTopLeft.Anchor=center-right") == ArtFrame(x: 352, y: 135, width: 40, height: 30))
        #expect(place(.center, "ArtCenter.Anchor=top-left") == ArtFrame(x: 8, y: 8, width: 40, height: 30))
    }

    @Test func anchorNamesIgnoreCaseAndUnknownOnesFallBackToTheSlotsOwnCorner() {
        #expect(place(.bottomRight, "ArtBottomRight.Anchor=Top-Left") == ArtFrame(x: 8, y: 8, width: 40, height: 30))
        #expect(place(.bottomRight, "ArtBottomRight.Anchor=middle") == place(.bottomRight))
    }

    @Test func offsetsMoveRightAndDownAndAreKeptInsideTheArea() {
        #expect(place(.topRight, "ArtTopRight.OffsetX=-20\nArtTopRight.OffsetY=50") == ArtFrame(x: 332, y: 58, width: 40, height: 30))
        #expect(place(.topRight, "ArtTopRight.OffsetX=5000") == ArtFrame(x: 360, y: 8, width: 40, height: 30))   // flush with the right edge
        #expect(place(.topLeft, "ArtTopLeft.OffsetX=-5000\nArtTopLeft.OffsetY=-5000") == ArtFrame(x: 0, y: 0, width: 40, height: 30))
    }

    @Test func scaleIsAWholeNumberFromOneToFour() {
        #expect(place(.topLeft, "ArtTopLeft.Scale=2") == ArtFrame(x: 8, y: 8, width: 80, height: 60))
        #expect(place(.topLeft, "ArtTopLeft.Scale=9") == ArtFrame(x: 8, y: 8, width: 160, height: 120))
        #expect(place(.topLeft, "ArtTopLeft.Scale=0") == place(.topLeft))
        #expect(place(.topLeft, "ArtTopLeft.Scale=1.5") == place(.topLeft))
    }

    @Test func aPictureThatDoesNotFitWithItsMarginsIsLeftOut() {
        #expect(place(.topLeft, sprite: (40, 30), area: (50, 300)) == nil)
        #expect(place(.topLeft, "ArtTopLeft.Scale=4", sprite: (40, 30), area: (400, 100)) == nil)
    }

    @Test func nonNumbersInOffsetsAreIgnored() {
        #expect(place(.topRight, "ArtTopRight.OffsetX=left\nArtTopRight.OffsetY=") == place(.topRight))
    }

    @Test func scrollingIsOptIn() {
        #expect(!ArtPlacement(slot: .topLeft, ini: nil).scrolls)
        #expect(ArtPlacement(slot: .topLeft, ini: SkinIni(text: "ArtTopLeft.Scroll=scroll")).scrolls)
        #expect(!ArtPlacement(slot: .topLeft, ini: SkinIni(text: "ArtTopLeft.Scroll=fixed")).scrolls)
        #expect(!ArtPlacement(slot: .topLeft, ini: SkinIni(text: "ArtTopLeft.Scroll=sideways")).scrolls)
    }

    @Test func settingsForOneSlotDoNotAffectAnother() {
        #expect(place(.topLeft, "ArtTopRight.Anchor=center\nArtTopRight.Scale=3") == place(.topLeft))
    }
}

import Foundation
import Testing
@testable import NotepadCore

@Suite struct SkinFontsTests {
    private func fonts(_ ini: String) -> SkinFonts { SkinFonts(ini: SkinIni(text: ini)) }

    @Test func aSkinWithoutFontKeysChangesNothing() {
        #expect(fonts("") == SkinFonts())
        #expect(SkinFonts(ini: nil) == SkinFonts())
        #expect(SkinFonts().smoothing)
    }

    @Test func interfaceAndEditorFontsAreNamedSeparately() {
        let f = fonts("Font=Monaco\nEditorFont=Courier New")
        #expect(f.interfaceName == "Monaco")
        #expect(f.editorName == "Courier New")
    }

    @Test func sizesAreWholeNumbersKeptToASaneRange() {
        #expect(fonts("FontSize=11").interfaceSize == 11)
        #expect(fonts("FontSize=2").interfaceSize == SkinFonts.interfaceSizes.lowerBound)
        #expect(fonts("FontSize=90").interfaceSize == SkinFonts.interfaceSizes.upperBound)
        #expect(fonts("EditorFontSize=1").editorSize == SkinFonts.editorSizes.lowerBound)
        #expect(fonts("EditorFontSize=500").editorSize == SkinFonts.editorSizes.upperBound)
        #expect(fonts("FontSize=big").interfaceSize == nil)
        #expect(fonts("FontSize=11.5").interfaceSize == nil)
    }

    @Test func smoothingIsOffOnlyWhenTheSkinSaysOff() {
        #expect(!fonts("FontSmooth=off").smoothing)
        #expect(!fonts("FontSmooth=OFF").smoothing)
        #expect(fonts("FontSmooth=on").smoothing)
        #expect(fonts("FontSmooth=maybe").smoothing)
    }

    @Test func fontNamesAreTrimmedAndBlankOnesIgnored() {
        #expect(fonts("Font=   Silkscreen  ").interfaceName == "Silkscreen")
        #expect(fonts("Font=").interfaceName == nil)
        #expect(fonts("EditorFont=   ").editorName == nil)
    }

    @Test func absurdOrUnprintableNamesAreIgnoredBecauseSkinsAreUntrusted() {
        #expect(fonts("Font=" + String(repeating: "A", count: 65)).interfaceName == nil)
        #expect(fonts("Font=Mon\u{7}aco").interfaceName == nil)
        #expect(fonts("Font=/Library/Fonts/Evil.ttf").interfaceName == nil)
    }

    @Test func aPackageExposesItsFonts() throws {
        let zip = ZipFixture.build([.init(name: "notepad.txt", data: Data("Font=Monaco\nFontSmooth=off".utf8))])
        let package = try SkinPackage(archiveData: zip, format: .npsz)
        #expect(package.fonts.interfaceName == "Monaco")
        #expect(!package.fonts.smoothing)
    }
}

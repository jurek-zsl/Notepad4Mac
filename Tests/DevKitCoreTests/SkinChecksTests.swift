import CoreGraphics
import Foundation
import ImageIO
import NotepadCore
import Testing
@testable import DevKitCore

enum Picture {
    static func make(_ width: Int, _ height: Int, _ type: String = "public.png") -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for i in 0..<40 {   // some detail, so that cutting the file short loses something
            context.setFillColor(CGColor(red: Double(i % 7) / 7, green: Double(i % 5) / 5, blue: 0.5, alpha: 1))
            context.fill(CGRect(x: i * width / 40, y: i * 13 % height, width: max(1, width / 9), height: max(1, height / 5)))
        }
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return data as Data
    }
    static func bmp(_ width: Int, _ height: Int) -> Data { make(width, height, "com.microsoft.bmp") }
}

@Suite struct SkinChecksTests {
    private func check(_ texts: [String: String] = [:], data: [String: Data] = [:], oversized: [String: Int] = [:], unused: [String] = [], skipped: [String] = [],
                       art: [ArtCorner: ArtResult] = [:], fonts: Set<String> = ["Monaco"]) -> [Problem] {
        SkinChecks.check(files: texts.mapValues { Data($0.utf8) }.merging(data) { $1 }, oversized: oversized, unused: unused, skipped: skipped,
                         context: SkinCheckContext(base: .light, art: art, isFontInstalled: fonts.contains))
    }

    /// The smallest folder that shows each problem, and what it should say.
    private func sample(_ code: ProblemCode) -> (problems: [Problem], message: String) {
        let mb = 1024 * 1024
        switch code {
        case .noSkinFiles: return (check(), "The folder has no files a skin uses. Add notepad.txt to start.")
        case .unreadablePicture: return (check(data: ["art-center.png": Data("no".utf8)]), "art-center.png is not a readable PNG or BMP picture.")
        case .pictureTooLarge: return (check(data: ["art-center.png": Picture.make(600, 512)]), "art-center.png is 600 x 512. The limit is 512 x 512.")
        case .fileTooLarge: return (check(oversized: ["art-center.png": 9 * mb]), "art-center.png is 9 MB. The limit is 8 MB per file.")
        case .totalTooLarge:
            let big = Data(count: 7 * mb)
            return (check(data: ["pledit.txt": big, "notepad.txt": big, "a": big].merging(["art-center.png": big, "pledit.bmp": big, "titlebar.bmp": big]) { $1 }),
                    "The files are 35 MB together. The limit is 32 MB.")
        case .badColor: return (check(["notepad.txt": "MenuFG=#58FF5"]), "“#58FF5” is not a colour, so MenuFG is ignored. Use #RRGGBB.")
        case .badNumber: return (check(["notepad.txt": "FontSize=big"]), "“big” is not a whole number, so FontSize is ignored. It can be 9 to 16.")
        case .outOfRange: return (check(["notepad.txt": "FontSize=40"]), "FontSize is 40, so 16 is used. It can be 9 to 16.")
        case .badChoice: return (check(["notepad.txt": "ArtCenter.Scroll=yes"]), "“yes” is ignored. ArtCenter.Scroll can be fixed or scroll.")
        case .unknownKey: return (check(["notepad.txt": "MenuColor=#000000"]), "Notepad4Mac does not know “MenuColor”.")
        case .repeatedKey: return (check(["notepad.txt": "Name=A\n\nname=B"]), "name is already set on line 1. Only the first one counts.")
        case .fontNotInstalled: return (check(["notepad.txt": "Font=Silkscreen"]), "“Silkscreen” is not installed on this Mac, so the normal font is used.")
        case .tooFaint: return (check(["notepad.txt": "MenuBG=#000000\nMenuFG=#111111"]), "MenuFG is too faint on MenuBG, so both are ignored and the page colours are used.")
        case .hardToRead: return (check(["notepad.txt": "StatusBG=#000000\nStatusFG=#111111"]), "StatusFG is hard to read on StatusBG. The app shows it anyway.")
        case .needsPartner: return (check(["pledit.txt": "NormalBG=#FFFFFF"]), "NormalBG is ignored until Normal is set too.")
        case .bitmapTooSmall: return (check(data: ["titlebar.bmp": Picture.bmp(20, 27)]), "titlebar.bmp is 20 x 27, too small for the close button. The normal drawing is used there.")
        case .pictureHidden:
            return (check(data: ["art-center.png": Picture.make(8, 8), "art-top-right.png": Picture.make(8, 8)], art: [.center: .overlaps(.topRight)]),
                    "Hidden: it would cover art-top-right.png.")
        case .unusedFile: return (check(["notepad.txt": "Name=A"], unused: ["notes.md"]), "notes.md is not used by a skin and is left out of the package.")
        case .notRegular: return (check(["notepad.txt": "Name=A"], skipped: ["backup"]), "backup is a folder or a link and is left out of the package.")
        }
    }

    @Test(arguments: ProblemCode.allCases) func everyProblemHasASample(_ code: ProblemCode) throws {
        let (problems, message) = sample(code)
        let found = try #require(problems.first { $0.code == code }, "\(problems)")
        #expect(found.message == message)
        #expect(found.severity == code.severity)
        if code != .totalTooLarge { #expect(problems.count == 1, "\(problems)") }
    }

    @Test func errorsAreTheOnesTheSpecNames() {
        #expect(Set(ProblemCode.allCases.filter { $0.severity == .error }) == [.noSkinFiles, .unreadablePicture, .pictureTooLarge, .fileTooLarge, .totalTooLarge])
    }

    @Test func bundledSkinsHaveNoErrors() throws {
        for skin in Repo.skinNames {
            let problems = SkinChecks.check(files: try Repo.skin(skin), context: SkinCheckContext(base: .light, art: [:], isFontInstalled: { _ in true }))
            #expect(problems.isEmpty, "\(skin): \(problems.map(\.message))")
        }
    }

    @Test func aPictureCutShortIsUnreadable() throws {
        for (name, whole) in [("art-center.png", Picture.make(200, 200)), ("art-center.bmp", Picture.bmp(200, 200)), ("pledit.bmp", try Repo.skin("Amber")["pledit.bmp"]!)] {
            #expect(check(data: [name: whole]).isEmpty, "\(name)")
            #expect(check(data: [name: whole.prefix(whole.count / 2)]).map(\.code) == [.unreadablePicture], "\(name)")
        }
    }

    @Test func linesMatchTheEditor() throws {
        let text = "; one\r\nName=A\r\nMenuBG=red\r\n"
        let p = try #require(check(["Notepad.txt": text]).first)
        #expect(p.file == "Notepad.txt" && p.line == 3)
        #expect((text as NSString).substring(with: NSRange(try #require(p.range))) == "red")
    }

    @Test func commentsAreNotKeys() { #expect(check(["notepad.txt": "; MenuBG=red\n# Foo=1\n[Bar]\nName=A"]).isEmpty) }

    @Test func winampsOwnFontKeyIsFine() { #expect(check(["pledit.txt": "[Text]\nFont=Arial\nNormal=#000000\nNormalBG=#FFFFFF"]).isEmpty) }

    @Test func emptyValuesMeanNotSet() { #expect(check(["notepad.txt": "Name=\nMenuBG=\nFontSize=\nFont=\nArtCenter.Anchor="]).isEmpty) }

    @Test func aKeyInTheWrongFileSaysWhereItBelongs() {
        #expect(check(["pledit.txt": "MenuBG=#000000"]).map(\.message) == ["MenuBG belongs in notepad.txt. It does nothing here."])
    }

    @Test func selectedTextIsWhite() {
        #expect(check(["pledit.txt": "SelectedBG=#FFFF80"]).map(\.message).contains("Selected text is white and hard to read on SelectedBG. The app shows it anyway."))
    }

    @Test func onlyTheKeyThatIsSetIsBlamed() {
        #expect(check(["notepad.txt": "MenuFG=#FFFFFF"]).map(\.message) == ["MenuFG is too faint on the page colour, so it is ignored."])
    }

    @Test func aBitmapPictureBehindAPNGIsUnused() {
        let p = check(data: ["art-center.png": Picture.make(8, 8), "art-center.bmp": Data("damaged".utf8)])
        #expect(p.map(\.message) == ["art-center.bmp is not used, because there is an art-center.png."])
    }

    @Test func manyUnusedFilesAreOneLine() {
        let p = check(["notepad.txt": "Name=A"], unused: (0..<500).map { "f\($0)" })
        #expect(p.count == 11 && p.last?.message == "490 more files are not used by a skin and are left out of the package.")
    }

    @Test func errorsComeFirst() {
        #expect(check(["notepad.txt": "Foo=1"], data: ["art-center.png": Data()]).map(\.severity) == [.error, .warning])
    }
}

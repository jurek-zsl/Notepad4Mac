import CoreGraphics
import Foundation
import ImageIO
import NotepadCore

public enum ProblemCode: CaseIterable, Sendable {
    case noSkinFiles, unreadablePicture, pictureTooLarge, fileTooLarge, totalTooLarge
    case badColor, badNumber, outOfRange, badChoice, unknownKey, repeatedKey, fontNotInstalled
    case tooFaint, hardToRead, needsPartner, bitmapTooSmall, pictureHidden, unusedFile, notRegular

    public enum Severity: Int, Sendable { case error, warning }

    /// Errors stop packing, because the app would refuse the skin; warnings do not.
    public var severity: Severity {
        switch self {
        case .noSkinFiles, .unreadablePicture, .pictureTooLarge, .fileTooLarge, .totalTooLarge: return .error
        default: return .warning
        }
    }
}

public struct Problem: Equatable, Sendable {
    public let code: ProblemCode
    public let file: String?
    /// 1-based, as the code editor counts.
    public let line: Int?
    /// UTF-16 offsets in the file's text.
    public let range: Range<Int>?
    public let message: String
    public var severity: ProblemCode.Severity { code.severity }
}

/// What the checks need to know that is not in the files.
public struct SkinCheckContext {
    public let base: Theme
    /// What became of each picture in the preview window.
    public let art: [ArtCorner: ArtResult]
    public let isFontInstalled: (String) -> Bool

    public init(base: Theme, art: [ArtCorner: ArtResult], isFontInstalled: @escaping (String) -> Bool) {
        self.base = base
        self.art = art
        self.isFontInstalled = isFontInstalled
    }
}

/// Finds everything in a skin that the app would refuse, ignore or quietly correct.
public enum SkinChecks {
    private static let limits = ZipLimits()
    private static let listedUnusedFiles = 10

    public static func check(files: [String: Data], oversized: [String: Int] = [:], unused: [String] = [], skipped: [String] = [], context: SkinCheckContext) -> [Problem] {
        var problems: [Problem] = []
        func add(_ code: ProblemCode, _ file: String?, _ message: String, line: Int? = nil, range: Range<Int>? = nil) {
            problems.append(Problem(code: code, file: file, line: line, range: range, message: message))
        }
        let (used, rest) = SkinCatalog.usedFiles(among: files.keys)
        if used.isEmpty, oversized.isEmpty { add(.noSkinFiles, nil, "The folder has no files a skin uses. Add notepad.txt to start.") }

        for (name, size) in oversized { add(.fileTooLarge, name, "\(name) is \(megabytes(size)). The limit is \(megabytes(limits.maxEntryBytes)) per file.") }
        let total = used.values.reduce(0) { $0 + files[$1]!.count } + oversized.values.reduce(0, +)
        if total > limits.maxTotalBytes, oversized.isEmpty { add(.totalTooLarge, nil, "The files are \(megabytes(total)) together. The limit is \(megabytes(limits.maxTotalBytes)).") }

        for (known, name) in used where !known.hasSuffix(".txt") { checkPicture(name, known: known, files[name]!, add: { add($0, name, $1) }) }

        // Text
        var texts: [SkinTextFile: Text] = [:]
        for file in SkinTextFile.allCases {
            guard let name = used[file.rawValue], let data = files[name] else { continue }
            let text = Text(file: file, name: name, string: ProjectText(data: data).string)
            texts[file] = text
            checkValues(text, context: context) { add($0, name, $1, line: text.index.line(at: $2.lowerBound), range: $2) }
        }
        checkColors(texts, context: context) { code, key, message in
            let entry = key.flatMap { ref in texts[ref.file]?.first[ref.name.lowercased()] }
            add(code, key.flatMap { texts[$0.file]?.name }, message, line: entry.flatMap { e in texts[key!.file]?.index.line(at: e.keyRange.lowerBound) }, range: entry?.valueRange)
        }

        // Files
        for slot in ArtCorner.allCases {
            guard let name = used["\(slot.rawValue).png"] ?? used["\(slot.rawValue).bmp"], let result = context.art[slot] else { continue }
            switch result {
            case .shown: break
            case .tooSmall: add(.pictureHidden, name, "Hidden: the preview window is too small for it.")
            case .overlaps(let other): add(.pictureHidden, name, "Hidden: it would cover \(used["\(other.rawValue).png"] ?? used["\(other.rawValue).bmp"] ?? "another picture").")
            }
        }
        for name in rest {
            let png = (name as NSString).deletingPathExtension + ".png"
            if used[png.lowercased()] != nil { add(.unusedFile, name, "\(name) is not used, because there is an \(png).") } else { add(.unusedFile, name, "\(name) is not used by a skin and is left out of the package.") }
        }
        for name in unused.prefix(listedUnusedFiles) { add(.unusedFile, name, "\(name) is not used by a skin and is left out of the package.") }
        if unused.count > listedUnusedFiles { add(.unusedFile, nil, "\(unused.count - listedUnusedFiles) more files are not used by a skin and are left out of the package.") }
        for name in skipped { add(.notRegular, name, "\(name) is a folder or a link and is left out of the package.") }

        return problems.enumerated().sorted { a, b in
            func order(_ p: (offset: Int, element: Problem)) -> (Int, String, Int, Int) {
                (p.element.severity.rawValue, p.element.file ?? "\u{10FFFF}", p.element.line ?? 0, p.offset)
            }
            return order(a) < order(b)
        }.map(\.element)
    }

    private static func megabytes(_ bytes: Int) -> String {
        let tenths = (Double(bytes) / 1024 / 1024 * 10).rounded(.up) / 10
        return (tenths == tenths.rounded() ? String(Int(tenths)) : String(tenths)) + " MB"
    }

    // MARK: pictures

    private static func checkPicture(_ name: String, known: String, _ data: Data, add: (ProblemCode, String) -> Void) {
        let isArt = known.hasPrefix("art-"), limit = isArt ? SkinPackage.maxArtDimension : SkinPackage.maxBitmapDimension
        guard let size = isArt ? ImageInfo.size(of: data) : BMPInfo.size(of: data) else {
            return add(.unreadablePicture, "\(name) is not a readable \(isArt ? "PNG or BMP picture" : "BMP bitmap").")
        }
        guard size.width <= limit, size.height <= limit else {
            return add(.pictureTooLarge, "\(name) is \(size.width) x \(size.height). The limit is \(limit) x \(limit).")
        }
        guard isComplete(data, size) else { return add(.unreadablePicture, "\(name) is damaged or not finished.") }
        let missing = SkinCatalog.parts.filter { part in part.sprites.contains { $0.file == known && !$0.rect.fits(in: size) } }.map { "the " + $0.name.lowercased() }
        if !missing.isEmpty {
            add(.bitmapTooSmall, "\(name) is \(size.width) x \(size.height), too small for \(list(missing, "and")). The normal drawing is used there.")
        }
    }

    /// True if the whole picture can be decoded. Its size has been checked before.
    private static func isComplete(_ data: Data, _ size: PixelSize) -> Bool {
        // ImageIO fills in the missing rows of a bitmap that was cut short, so its length is worked out from the header.
        let head = [UInt8](data.prefix(34))
        if head.count == 34, head[0] == 0x42, head[1] == 0x4D {
            func number(_ i: Int, _ count: Int) -> Int { (0..<count).reduce(0) { $0 | Int(head[i + $1]) << (8 * $1) } }
            let isOld = number(14, 4) == 12, bits = number(isOld ? 24 : 28, 2), compression = isOld ? 0 : number(30, 4)
            if compression == 0 || compression == 3, data.count < number(10, 4) + (size.width * bits + 31) / 32 * 4 * size.height { return false }
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetStatus(source) == .statusComplete,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }
        return image.dataProvider?.data != nil && CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }

    static func list(_ items: [String], _ word: String) -> String {
        items.count < 2 ? items.joined() : items.dropLast().joined(separator: ", ") + " \(word) " + items.last!
    }

    // MARK: values

    private struct Text {
        let file: SkinTextFile
        let name: String
        let entries: [SkinIni.Entry]
        let first: [String: SkinIni.Entry]
        let index: LineIndex
        let ini: SkinIni

        init(file: SkinTextFile, name: String, string: String) {
            self.file = file
            self.name = name
            entries = SkinIni.entries(in: string)
            first = Dictionary(entries.map { ($0.key.lowercased(), $0) }) { a, _ in a }
            index = LineIndex(string)
            ini = SkinIni(text: string)
        }
    }

    private static func checkValues(_ text: Text, context: SkinCheckContext, add: (ProblemCode, String, Range<Int>) -> Void) {
        for entry in text.entries {
            let ref = SkinKeyRef(file: text.file, name: entry.key), value = entry.value
            guard let key = SkinCatalog.key(ref) else {
                if SkinCatalog.isIgnored(ref) { continue }
                let other: SkinTextFile = text.file == .pledit ? .notepad : .pledit
                if let elsewhere = SkinCatalog.key(SkinKeyRef(file: other, name: entry.key)) {
                    add(.unknownKey, "\(elsewhere.ref.name) belongs in \(other.rawValue). It does nothing here.", entry.keyRange)
                } else {
                    add(.unknownKey, "Notepad4Mac does not know “\(entry.key)”.", entry.keyRange)
                }
                continue
            }
            if let first = text.first[entry.key.lowercased()], first != entry {
                add(.repeatedKey, "\(entry.key) is already set on line \(text.index.line(at: first.keyRange.lowerBound)). Only the first one counts.", entry.keyRange)
                continue
            }
            guard !value.isEmpty else { continue }   // the same as not there
            let name = key.ref.name
            switch key.kind {
            case .color:
                if SkinIni.color(from: value) == nil { add(.badColor, "“\(value)” is not a colour, so \(name) is ignored. Use #RRGGBB.", entry.valueRange) }
            case .number(let range):
                let allowed = "It can be \(range.lowerBound) to \(range.upperBound)."
                if let n = Int(value) {
                    if !range.contains(n) { add(.outOfRange, "\(name) is \(n), so \(min(max(n, range.lowerBound), range.upperBound)) is used. \(allowed)", entry.valueRange) }
                } else {
                    add(.badNumber, "“\(value)” is not a whole number, so \(name) is ignored. \(allowed)", entry.valueRange)
                }
            case .choice(let choices):
                if !choices.contains(value.lowercased()) { add(.badChoice, "“\(value)” is ignored. \(name) can be \(list(choices, "or")).", entry.valueRange) }
            case .font:
                if !context.isFontInstalled(value) { add(.fontNotInstalled, "“\(value)” is not installed on this Mac, so the normal font is used.", entry.valueRange) }
            case .text: break
            }
        }
    }

    // MARK: colours

    private static func checkColors(_ texts: [SkinTextFile: Text], context: SkinCheckContext, add: (ProblemCode, SkinKeyRef?, String) -> Void) {
        let explained = SkinPalette.explain(pledit: texts[.pledit]?.ini, notepad: texts[.notepad]?.ini, fallback: context.base)
        /// The key that sets a colour, or words for a colour that no key sets.
        func describe(_ color: ThemeColor, _ key: SkinKeyRef?) -> String {
            if let key { return key.name }
            switch color {
            case .page: return "the page colour"
            case .pageText: return "the text colour"
            case .menuText, .statusText: return "the menu text"
            default: return "the menu colour"
            }
        }
        func sentence(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

        for note in explained.notes {
            switch note {
            case let .needsPartner(key, missing): add(.needsPartner, key, "\(key.name) is ignored until \(missing.name) is set too.")
            case let .tooFaint(text, background, keys):
                func key(_ color: ThemeColor) -> SkinKeyRef? { keys.first { SkinCatalog.ownKeys(for: color).contains($0) } }
                let textKey = key(text), backgroundKey = key(background)
                let what = "\(describe(text, textKey)) is too faint on \(describe(background == .menuStrip && backgroundKey == nil ? .page : background, backgroundKey))"
                let result = keys.count == 2 ? "both are ignored and the \(text == .pageText ? "app's own" : "page") colours are used" : "it is ignored"
                add(.tooFaint, textKey ?? backgroundKey, sentence(keys.count == 2 || textKey != nil ? "\(what), so \(result)." : "\(what), so \(backgroundKey!.name) is ignored."))
            }
        }

        // The app corrects only the page and the menu; everywhere else a faint text stays faint.
        func origin(_ color: ThemeColor) -> SkinKeyRef? { if case .key(let ref) = explained.origins[color] { ref } else { nil } }
        func isFaint(_ a: RGB, _ b: RGB) -> Bool { a.contrastRatio(with: b) < SkinPalette.minimumContrast }
        for (text, background) in [(ThemeColor.statusText, ThemeColor.statusBar), (.menuText, .hover)] {
            let a = origin(text), b = origin(background)
            guard a != nil || b != nil, isFaint(explained.theme[text], explained.theme[background]) else { continue }
            // The highlight is taken from the selection when it has no key of its own; the next check reports that one.
            add(.hardToRead, b ?? a, sentence("\(describe(text, a)) is hard to read on \(describe(background, b)). The app shows it anyway."))
        }
        if let key = origin(.selection), isFaint(RGB(hex: 0xFFFFFF), explained.theme.selection) {
            add(.hardToRead, key, "Selected text is white and hard to read on \(key.name). The app shows it anyway.")
        }
    }
}

public extension SkinCatalog {
    /// The files a skin of this app uses, in lower case: all the loader knows but the two pictures that only a Winamp skin shows.
    static let fileNames = SkinPackage.knownFileNames.subtracting(["main.bmp", "eqmain.bmp"])

    /// Which of these files count, by their lowercased name, and which do not: the loader takes the PNG when there is a BMP for the same picture.
    static func usedFiles(among names: some Collection<String>) -> (used: [String: String], rest: [String]) {
        let index = SkinFileIndex(names: names.sorted())
        var used: [String: String] = [:]
        for name in fileNames { used[name] = index[name] }
        for slot in ArtCorner.allCases where used["\(slot.rawValue).png"] != nil { used["\(slot.rawValue).bmp"] = nil }
        return (used, names.filter { !used.values.contains($0) }.sorted())
    }
}

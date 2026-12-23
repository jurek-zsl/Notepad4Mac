import Foundation

public enum SkinError: Error, Equatable, Sendable {
    case notASkin, badBitmap, zip(ZipError)
}

/// The picture slots of a skin: one file per slot (`art-top-left.png` ...). Each slot has a default place, a corner (or the
/// middle for the watermark), which `notepad.txt` can override; see `ArtPlacement`.
public enum ArtCorner: String, CaseIterable, Sendable, Hashable {
    case topLeft = "art-top-left", topRight = "art-top-right", bottomLeft = "art-bottom-left", bottomRight = "art-bottom-right"
    case center = "art-center"
}

/// Finds a skin's files by name: case-insensitively on the last path component, the shallowest match first.
public struct SkinFileIndex: Sendable {
    private var entries: [String: (depth: Int, name: String)] = [:]

    public init(names: [String]) {
        for name in names {
            let parts = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: false)
            guard let last = parts.last, !last.isEmpty else { continue }   // directory entry
            let key = last.lowercased()
            if let existing = entries[key], existing.depth <= parts.count { continue }
            entries[key] = (parts.count, name)
        }
    }

    /// The stored name of the file with this lowercased name.
    public subscript(lowercasedName: String) -> String? { entries[lowercasedName]?.name }
}

/// The parts of a `.wsz` that Notepad4Mac uses, pulled out of the zip in memory. Names match case-insensitively on
/// the last path component, the shallowest match wins, and anything else in the zip is ignored.
public struct SkinPackage: Sendable {
    public static let maxBitmapDimension = 2048
    /// Largest side of an `.npsz` picture; they are drawn pixel for pixel, so bigger ones would not fit a window anyway.
    public static let maxArtDimension = 512

    public let pleditBMP, titlebarBMP, npMenuBMP, npStatusBMP: Data?
    /// Winamp's player and equaliser window pictures, used only as optional backdrop art.
    public let mainBMP, eqmainBMP: Data?
    public let format: SkinFormat
    /// `.npsz` only: the PNG or BMP pictures for the four corners of the text area, exactly as the author made them.
    public let art: [ArtCorner: Data]
    /// Where each picture goes: the slot's corner unless `notepad.txt` says otherwise.
    public let artPlacements: [ArtCorner: ArtPlacement]
    /// Fonts the skin asks for (installed fonts by name).
    public let fonts: SkinFonts
    /// From `notepad.txt`: `Name=`, `Author=` and `ArtStrength=` (0 to 100; nil if absent or not a number).
    public let name, author: String?
    public let artStrength: Int?
    public let pleditIni, notepadIni: SkinIni?

    public init(archiveData: Data, format: SkinFormat = .wsz) throws {
        do { try self.init(.zip(ZipArchive(data: archiveData)), format: format) } catch let e as ZipError { throw SkinError.zip(e) }
    }

    /// A skin that is not zipped (yet): its files by name.
    public init(files: [String: Data], format: SkinFormat = .npsz) throws {
        try self.init(.files(files), format: format)
    }

    private enum Source {
        case zip(ZipArchive), files([String: Data])
    }

    private init(_ source: Source, format: SkinFormat) throws {
        self.format = format
        let index: SkinFileIndex
        switch source {
        case .zip(let zip): index = SkinFileIndex(names: zip.entryNames)
        case .files(let files): index = SkinFileIndex(names: files.keys.sorted())
        }
        func file(_ wanted: String) throws -> Data? {
            guard let name = index[wanted] else { return nil }
            switch source {
            case .zip(let zip): return try zip.contents(of: name)
            case .files(let files): return files[name]
            }
        }
        func bitmap(_ wanted: String) throws -> Data? {
            guard let data = try file(wanted) else { return nil }
            guard let size = BMPInfo.size(of: data), size.width <= Self.maxBitmapDimension, size.height <= Self.maxBitmapDimension
            else { throw SkinError.badBitmap }
            return data
        }
        func ini(_ wanted: String) throws -> SkinIni? {
            guard let data = try file(wanted) else { return nil }
            return SkinIni(text: String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? "")
        }

        pleditBMP = try bitmap("pledit.bmp")
        titlebarBMP = try bitmap("titlebar.bmp")
        npMenuBMP = try bitmap("npmenu.bmp")
        npStatusBMP = try bitmap("npstatus.bmp")
        mainBMP = try bitmap("main.bmp")
        eqmainBMP = try bitmap("eqmain.bmp")
        pleditIni = try ini("pledit.txt")
        let notepad = try ini("notepad.txt")
        notepadIni = notepad

        var pictures: [ArtCorner: Data] = [:]
        if format == .npsz {
            for corner in ArtCorner.allCases {
                for ext in ["png", "bmp"] {
                    guard let data = try file(corner.rawValue + "." + ext) else { continue }
                    guard let size = ImageInfo.size(of: data), size.width <= Self.maxArtDimension, size.height <= Self.maxArtDimension
                    else { throw SkinError.badBitmap }
                    pictures[corner] = data
                    break   // PNG wins over BMP for the same corner
                }
            }
        }
        art = pictures
        artPlacements = Dictionary(uniqueKeysWithValues: ArtCorner.allCases.map { ($0, ArtPlacement(slot: $0, ini: notepad)) })
        fonts = SkinFonts(ini: notepad)
        name = notepadIni?.value("Name").flatMap { $0.isEmpty ? nil : $0 }
        author = notepadIni?.value("Author").flatMap { $0.isEmpty ? nil : $0 }
        artStrength = notepadIni?.value("ArtStrength").flatMap { Int($0) }.map { min(max($0, 0), 100) }

        if art.isEmpty, pleditBMP == nil, titlebarBMP == nil, npMenuBMP == nil, npStatusBMP == nil, pleditIni == nil, notepadIni == nil {
            throw SkinError.notASkin
        }
    }

    public func theme(fallback: Theme) -> Theme {
        SkinPalette.theme(pledit: pleditIni, notepad: notepadIni, fallback: fallback)
    }
}

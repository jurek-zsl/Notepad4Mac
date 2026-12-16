import Foundation

public enum SkinError: Error, Equatable, Sendable {
    case notASkin, badBitmap, zip(ZipError)
}

/// The parts of a `.wsz` that Notepad4Mac uses, pulled out of the zip in memory. Names match case-insensitively on
/// the last path component, the shallowest match wins, and anything else in the zip is ignored.
public struct SkinPackage: Sendable {
    public static let maxBitmapDimension = 2048

    public let pleditBMP, titlebarBMP, npMenuBMP, npStatusBMP: Data?
    /// Winamp's player and equaliser window pictures, used only as optional backdrop art.
    public let mainBMP, eqmainBMP: Data?
    public let pleditIni, notepadIni: SkinIni?

    public init(archiveData: Data) throws {
        let zip: ZipArchive
        do { zip = try ZipArchive(data: archiveData) } catch let e as ZipError { throw SkinError.zip(e) }

        // lowercased file name -> (depth, stored name)
        var index: [String: (depth: Int, name: String)] = [:]
        for name in zip.entryNames {
            let parts = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: false)
            guard let last = parts.last, !last.isEmpty else { continue }   // directory entry
            let key = last.lowercased()
            if let existing = index[key], existing.depth <= parts.count { continue }
            index[key] = (parts.count, name)
        }

        func file(_ wanted: String) throws -> Data? {
            guard let entry = index[wanted] else { return nil }
            do { return try zip.contents(of: entry.name) } catch let e as ZipError { throw SkinError.zip(e) }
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
        notepadIni = try ini("notepad.txt")
        if pleditBMP == nil, titlebarBMP == nil, npMenuBMP == nil, npStatusBMP == nil, pleditIni == nil, notepadIni == nil {
            throw SkinError.notASkin
        }
    }

    public func theme(fallback: Theme) -> Theme {
        SkinPalette.theme(pledit: pleditIni, notepad: notepadIni, fallback: fallback)
    }
}

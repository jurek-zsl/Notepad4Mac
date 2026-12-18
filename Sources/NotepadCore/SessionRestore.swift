import Foundation

/// Which files to open again when the app starts, from the list saved when it last closed.
public enum SessionRestore {
    /// No more windows than this come back at once; a saved list is data from disk, so it is bounded.
    public static let maxWindows = 12

    /// The saved paths that should open now, in their old order: absolute, still present, not listed twice (however the
    /// path is spelled) and not already open. Only existing files count towards `maxWindows`.
    public static func pathsToReopen(saved: [String], alreadyOpen: [String], exists: (String) -> Bool) -> [String] {
        var seen = Set(alreadyOpen.map(normalized))
        var result: [String] = []
        for path in saved {
            guard path.hasPrefix("/") else { continue }
            let clean = normalized(path)
            guard !seen.contains(clean), exists(clean) else { continue }
            seen.insert(clean)
            result.append(clean)
            if result.count == maxWindows { break }
        }
        return result
    }

    /// A window with several documents (tabs) never holds more than this many when it comes back.
    public static let maxDocumentsPerWindow = 100

    /// The saved list as windows of files. Older versions saved one flat list of paths, one window each; that still reads. Anything that is not
    /// a list of strings or a list of such lists is ignored, because the value comes from disk.
    public static func windows(fromStored value: Any?) -> [[String]] {
        if let nested = value as? [[String]] { return nested }
        if let flat = value as? [String] { return flat.map { [$0] } }
        guard let list = value as? [Any] else { return [] }
        return list.compactMap { ($0 as? [Any]).map { $0.compactMap { $0 as? String } } }.filter { !$0.isEmpty }
    }

    /// The saved windows that should open now: each window's files as `pathsToReopen` would pick them (nothing is opened twice, even across
    /// windows), windows left with no file dropped, at most `maxWindows` windows of `maxDocumentsPerWindow` files.
    public static func windowsToReopen(saved: [[String]], alreadyOpen: [String], exists: (String) -> Bool) -> [[String]] {
        var seen = Set(alreadyOpen.map(normalized))
        var result: [[String]] = []
        for window in saved {
            var files: [String] = []
            for path in window {
                guard path.hasPrefix("/") else { continue }
                let clean = normalized(path)
                guard !seen.contains(clean), exists(clean) else { continue }
                seen.insert(clean)
                files.append(clean)
                if files.count == maxDocumentsPerWindow { break }
            }
            guard !files.isEmpty else { continue }
            result.append(files)
            if result.count == maxWindows { break }
        }
        return result
    }

    private static func normalized(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
}

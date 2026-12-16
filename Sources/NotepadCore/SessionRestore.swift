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

    private static func normalized(_ path: String) -> String { URL(fileURLWithPath: path).standardizedFileURL.path }
}

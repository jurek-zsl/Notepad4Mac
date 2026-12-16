import Foundation

public enum RecentFiles {
    /// Menu titles for recent files: the file name, plus the folder name when two entries would otherwise look the same.
    public static func titles(for paths: [String]) -> [String] {
        let names = paths.map { ($0 as NSString).lastPathComponent }
        return zip(paths, names).map { path, name in
            guard names.filter({ $0 == name }).count > 1 else { return name }
            let folder = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
            return "\(name) — \(folder)"
        }
    }
}

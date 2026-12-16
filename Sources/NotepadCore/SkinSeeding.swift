import Foundation

/// Decides which skins shipped inside the app get copied into the user's skins folder. Each shipped skin is copied once:
/// a skin the user deleted stays deleted, and a skin added in a later version still reaches people who already had the app.
public enum SkinSeeding {
    /// The skins that version 1.0 shipped; people upgrading from it were seeded with exactly these.
    public static let originalNames = ["Amber.npsz", "Blueprint.npsz", "Phosphor.npsz"]

    /// - Parameters:
    ///   - bundled: skin file names inside the app.
    ///   - alreadySeeded: names copied (or deliberately skipped) by an earlier launch.
    ///   - existing: file names currently in the skins folder.
    /// - Returns: the names to copy now, and the full seeded set to remember afterwards.
    public static func plan(bundled: [String], alreadySeeded: Set<String>, existing: [String]) -> (copy: [String], seeded: Set<String>) {
        let have = Set(existing.map { $0.lowercased() })
        let copy = bundled.filter { !alreadySeeded.contains($0) && !have.contains($0.lowercased()) }
        return (copy, alreadySeeded.union(bundled))
    }
}

import Foundation

/// The two skin file types: Winamp's `.wsz`, and Notepad4Mac's own `.npsz` (same zip layout, plus pictures made for this app).
public enum SkinFormat: Sendable, Equatable {
    case wsz, npsz

    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "wsz": self = .wsz
        case "npsz": self = .npsz
        default: return nil
        }
    }

    public var fileExtension: String { self == .wsz ? "wsz" : "npsz" }

    /// The format a file name such as `Phosphor.npsz` says it has.
    public static func format(ofFileName name: String) -> SkinFormat? {
        SkinFormat(fileExtension: (name as NSString).pathExtension)
    }

    /// What the Skins menu shows for a skin file: its name without `.wsz`/`.npsz`, unless another
    /// installed file has the same name in the other format, which keeps the extension to tell them apart.
    public static func displayName(ofFileName name: String, among all: [String]) -> String {
        guard format(ofFileName: name) != nil else { return name }
        let stem = (name as NSString).deletingPathExtension.lowercased()
        let clashes = all.contains {
            $0 != name && format(ofFileName: $0) != nil && ($0 as NSString).deletingPathExtension.lowercased() == stem
        }
        return clashes ? name : (name as NSString).deletingPathExtension
    }
}

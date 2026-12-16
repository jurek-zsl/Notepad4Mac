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
}

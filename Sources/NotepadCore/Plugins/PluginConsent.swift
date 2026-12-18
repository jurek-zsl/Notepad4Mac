import CryptoKit
import Foundation

extension PluginManifest {
    /// Identifies what the user agreed to: the set of permissions and network hosts, in any order. A new version with the same permissions
    /// keeps its consent; asking for more (or different) ones does not.
    public var permissionFingerprint: String {
        let text = permissions.map(\.rawValue).sorted().joined(separator: ",") + ";" + hosts.sorted().joined(separator: ",")
            + ";" + (fileScope == .any ? "" : fileScope.rawValue)
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension PluginManifest {
    /// What the enable dialog and the Plugin Manager list, one line per permission, with the reach of file access spelled out.
    public var permissionSummaries: [String] {
        permissions.map { permission in
            guard fileScope == .workspace, permission == .filesRead || permission == .filesWrite else { return permission.summary }
            return permission.summary + " in the folders you open for it"
        }
    }
}

/// Which plugins the user has agreed to run, and with which permissions.
public struct PluginConsentStore {
    private var granted: [String: String]
    private let save: ([String: String]) -> Void

    public init(load: () -> [String: String], save: @escaping ([String: String]) -> Void) {
        granted = load()
        self.save = save
    }

    public func isGranted(_ manifest: PluginManifest) -> Bool { granted[manifest.id] == manifest.permissionFingerprint }

    public mutating func grant(_ manifest: PluginManifest) {
        granted[manifest.id] = manifest.permissionFingerprint
        save(granted)
    }

    public mutating func revoke(id: String) {
        granted[id] = nil
        save(granted)
    }
}

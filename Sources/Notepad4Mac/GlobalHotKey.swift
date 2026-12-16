import AppKit
import Carbon.HIToolbox

/// ⌃⌥N from anywhere. Uses Carbon's `RegisterEventHotKey`, which needs no permission (no Accessibility or Input
/// Monitoring), and only sees this one key combination, never other typing.
final class GlobalHotKey {
    static let shared = GlobalHotKey()
    var onPressed: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// False if another app already owns the combination.
    @discardableResult
    func register() -> Bool {
        if hotKey != nil { return true }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
                guard let userData else { return noErr }
                let key = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async { key.onPressed?() }
                return noErr
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        let id = EventHotKeyID(signature: 0x4E50_344D, id: 1)   // 'NP4M'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        hotKey = ref
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }
}

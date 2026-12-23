#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// The DevKit's own part of the app: the open project, its live preview, and the actions of the DevKit menu.
final class DevKitController: NSObject {
    static let shared = DevKitController()

    func start() {}
}
#endif

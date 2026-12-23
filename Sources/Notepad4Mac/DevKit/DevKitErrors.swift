#if DEVKIT
import DevKitCore
import Foundation
import NotepadCore

extension DevKitDialogs {
    /// What went wrong, in words for the person making the skin.
    static func describe(_ error: Error) -> String {
        switch error {
        case let SkinProject.SaveError.changedOutside(name): return "\(name) was changed by another program."
        case let SkinProject.SaveError.notAFile(name): return "\(name) is a folder or a link in the project, so it cannot be written."
        case SkinProject.SaveError.folderMissing: return "The project folder was moved or deleted."
        case SkinProject.SaveError.folderNotEmpty: return "That folder already has files in it. Choose a new or an empty one."
        case PackError.badName("") : return "The skin needs a name."
        case let PackError.badName(name): return "“\(name)” cannot be used as a name. Leave out / and :, do not start with a dot, and keep it under 200 letters."
        case let PackError.problems(problems): return problems.map(\.message).joined(separator: "\n")
        case PackError.unreadable: return "The finished package could not be read back, so it was not saved."
        case SkinError.notASkin: return "It has none of the files a skin uses."
        case SkinError.badBitmap: return "A picture in it is damaged or too large."
        case SkinError.zip, is ZipError: return "It is not a readable package."
        default: return error.localizedDescription
        }
    }
}
#endif

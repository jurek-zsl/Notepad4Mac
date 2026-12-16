import Foundation

/// Notepad's `.LOG` feature: a file whose first line is exactly `.LOG` gets the current time and date added at the end
/// each time it is opened, so it works as a simple journal.
public enum LogMode {
    /// What to append to `text` when it is opened (the stamp on a line of its own), or nil if it is not a `.LOG` file.
    public static func stampSuffix(for text: String, stamp: String) -> String? {
        guard isLog(text) else { return nil }
        let endsWithNewline = text.last == "\n" || text.last == "\r\n"
        return (endsWithNewline ? "" : "\n") + stamp + "\n"
    }

    private static func isLog(_ text: String) -> Bool {
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r\n" }
        return firstLine.hasPrefix(".LOG") && firstLine.dropFirst(4).allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" }
    }
}

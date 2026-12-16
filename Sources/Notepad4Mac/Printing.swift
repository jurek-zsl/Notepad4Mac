import AppKit

/// Print and Page Setup. The page settings (paper, orientation, margins) are shared by every window and remembered.
enum Printing {
    private static let defaultsKey = "pageSetup"

    /// Margins start at Notepad's 0.75 inch; whatever the user last chose in Page Setup replaces them.
    static let printInfo: NSPrintInfo = {
        let info = NSPrintInfo.shared
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let saved = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPrintInfo.self, from: data) {
            info.dictionary().addEntries(from: saved.dictionary() as! [NSPrintInfo.AttributeKey: Any])
        } else {
            info.leftMargin = 54; info.rightMargin = 54; info.topMargin = 54; info.bottomMargin = 54
        }
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.dictionary()[NSPrintInfo.AttributeKey("NSPrintHeaderAndFooter")] = true   // file name and date on top, page number below
        return info
    }()

    static func pageSetup() {
        let layout = NSPageLayout()
        guard layout.runModal(with: printInfo) == NSApplication.ModalResponse.OK.rawValue else { return }
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: printInfo, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    /// Prints the text with wrapped lines in the editor's font (at 100% zoom). With `pdf` set it writes that file
    /// instead of opening the print panel (the NOTEPAD_PRINTPDF check).
    static func print(text: String, font: NSFont, jobTitle: String, window: NSWindow?, pdf: URL? = nil) {
        let info = printInfo
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: max(width, 72), height: 100))
        view.isRichText = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = true
        view.textContainer?.widthTracksTextView = true
        view.drawsBackground = false
        view.font = font
        view.textColor = .black
        view.string = text
        view.sizeToFit()

        let operation = NSPrintOperation(view: view, printInfo: info)
        operation.jobTitle = jobTitle
        if let pdf {
            let copy = info.copy() as! NSPrintInfo
            copy.jobDisposition = .save
            copy.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = pdf
            let pdfOperation = NSPrintOperation(view: view, printInfo: copy)
            pdfOperation.jobTitle = jobTitle
            pdfOperation.showsPrintPanel = false
            pdfOperation.showsProgressPanel = false
            pdfOperation.run()
        } else {
            operation.showsPrintPanel = true
            operation.run()
        }
    }
}

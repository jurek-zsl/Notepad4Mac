#if DEVKIT
import AppKit
import DevKitCore

/// The list below the files: what the app would refuse, ignore or correct.
final class ProblemsPane: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var onSelect: ((Problem) -> Void)?
    private(set) var problems: [Problem] = []
    private let table = NSTableView()
    private let title = NSTextField(labelWithString: "")
    private let none = NSTextField(labelWithString: "No problems found.")

    init() {
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        title.textColor = .secondaryLabelColor
        none.textColor = .secondaryLabelColor
        table.addTableColumn(NSTableColumn(identifier: .init("problem")))
        table.headerView = nil
        table.style = .fullWidth
        table.usesAutomaticRowHeights = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Problems")
        let scroll = ToolsWindowController.scroll(table)
        for view in [title, scroll, none] { view.translatesAutoresizingMaskIntoConstraints = false; addSubview(view) }
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: topAnchor, constant: 6), title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6), scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            none.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), none.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ new: [Problem]) {
        title.stringValue = new.isEmpty ? "Problems" : "Problems (\(new.count))"
        none.isHidden = !new.isEmpty
        guard new != problems else { return }
        problems = new
        table.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { problems.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let problem = problems[row], isError = problem.severity == .error
        let icon = NSImageView(image: NSImage(systemSymbolName: isError ? "xmark.octagon.fill" : "exclamationmark.triangle.fill", accessibilityDescription: isError ? "Error" : "Warning")!)
        icon.contentTintColor = isError ? .systemRed : .systemOrange
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let place = NSTextField(labelWithString: problem.file.map { file in problem.line.map { "\(file):\($0)" } ?? file } ?? "")
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.widthAnchor.constraint(equalToConstant: 150).isActive = true
        let message = NSTextField(wrappingLabelWithString: problem.message)
        message.isSelectable = false
        let row = NSStackView(views: [icon, place, message])
        row.alignment = .firstBaseline
        row.spacing = 7
        row.edgeInsets = NSEdgeInsets(top: 3, left: 4, bottom: 3, right: 6)
        return row
    }

    @objc private func clicked() { if problems.indices.contains(table.clickedRow) { onSelect?(problems[table.clickedRow]) } }
}
#endif

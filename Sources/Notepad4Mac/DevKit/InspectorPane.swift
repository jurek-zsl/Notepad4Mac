#if DEVKIT
import AppKit
import DevKitCore
import NotepadCore

/// What the picked part of the window consists of, with a control for everything a skin can set.
final class InspectorPane: NSView {
    private final class Page: NSStackView { override var isFlipped: Bool { true } }

    private let parts = NSPopUpButton()
    private let size = NSTextField(labelWithString: "")
    private let page = Page()
    /// Bring the rows up to date without building them again, which would interrupt the colour panel or a field that is being typed in.
    private var updates: [() -> Void] = []
    private var shape = ""
    private weak var builtFor: SkinProject?
    private(set) var part: PartID?
    private var devKit: DevKitController { DevKitController.shared }

    init() {
        super.init(frame: .zero)
        parts.addItem(withTitle: "Whole Skin")
        parts.menu?.addItem(.separator())
        for part in SkinCatalog.parts {
            parts.addItem(withTitle: part.name)
            parts.lastItem?.representedObject = part.id
        }
        parts.target = self
        parts.action = #selector(partChosen)
        parts.setAccessibilityLabel("Part")
        size.textColor = .secondaryLabelColor
        page.orientation = .vertical
        page.alignment = .leading
        page.spacing = 12
        page.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 16, right: 14)
        let scroll = ToolsWindowController.scroll(page)
        scroll.drawsBackground = false
        for view in [parts, size, scroll, page] as [NSView] { view.translatesAutoresizingMaskIntoConstraints = false }
        [parts, size, scroll].forEach(addSubview)
        NSLayoutConstraint.activate([
            parts.topAnchor.constraint(equalTo: topAnchor, constant: 2), parts.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            size.centerYAnchor.constraint(equalTo: parts.centerYAnchor), size.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            size.leadingAnchor.constraint(greaterThanOrEqualTo: parts.trailingAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: parts.bottomAnchor, constant: 8), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            page.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), page.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func partChosen() {
        let id = parts.selectedItem?.representedObject as? PartID
        Inspect.shared.outline(id)
        show(id)
    }

    func show(_ id: PartID?) {
        part = id
        parts.selectItem(at: id.flatMap { id in parts.itemArray.firstIndex { $0.representedObject as? PartID == id } } ?? 0)
        refresh()
    }

    /// Call when the project changed. The rows are only made again when there are other ones to show.
    func refresh() {
        guard let project = devKit.project else { shape = ""; return }
        size.stringValue = part.flatMap(Inspect.shared.size(of:)).map { "\(Int($0.width.rounded())) × \(Int($0.height.rounded()))" } ?? ""
        let info = part.map(SkinCatalog.part)
        let files = (info?.pictures ?? []).map { name in "\(name) \(fileName(name).flatMap { project.files[$0]?.hashValue } ?? 0)" }
        let new = "\(project.folder.path)|\(info?.name ?? "")|\(files)"
        if new != shape { shape = new; build(info) }
        updates.forEach { $0() }
    }

    private func fileName(_ known: String) -> String? { devKit.project.flatMap { SkinFileIndex(names: Set($0.files.keys).union($0.oversized.keys).sorted())[known] } }

    // MARK: rows

    private var fields: [ValueField] {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        return all(page).compactMap { $0 as? ValueField }
    }

    /// Something is typed into a field that did not get to the project yet.
    var hasPendingValue: Bool { builtFor === devKit.project && fields.contains(where: \.isPending) }

    /// Takes over what is being typed, as Return would. For everything that saves, packs or closes the project.
    func commitEditing() { if hasPendingValue { fields.filter(\.isPending).forEach { $0.commit() } } }

    private func build(_ info: PartInfo?) {
        // A field that is taken away reports its value. That one belongs to the project it was made for.
        commitEditing()
        fields.forEach { $0.onCommit = nil }
        builtFor = devKit.project
        updates = []
        page.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let info else {
            SkinCatalog.details.forEach(addSetting)
            return
        }
        info.colors.forEach { addColor($0.label, $0.color) }
        if case .art(let slot) = info.id { addPictureSlot(slot, info) } else { info.pictures.forEach(addPictureFile) }
        info.settings.forEach(addSetting)
        info.sprites.forEach(addSprite)
        if let note = info.note { page.addArrangedSubview(small(note, wraps: true)) }
    }

    private func small(_ text: String, wraps: Bool = false) -> NSTextField {
        let label = wraps ? NSTextField(wrappingLabelWithString: text) : NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.isSelectable = false
        if wraps { label.preferredMaxLayoutWidth = 220; label.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true }
        return label
    }

    /// A row: what it is, its controls, and below them where the value comes from.
    private func addRow(_ name: String, _ controls: [NSView], _ below: [NSView]) {
        let label = NSTextField(wrappingLabelWithString: name)
        label.alignment = .right
        label.isSelectable = false
        label.preferredMaxLayoutWidth = 130
        label.widthAnchor.constraint(equalToConstant: 130).isActive = true
        controls.forEach { $0.setAccessibilityLabel(name) }
        let line = NSStackView(views: [label] + controls)
        line.spacing = 8
        let rest = NSStackView(views: below)
        rest.orientation = .vertical
        rest.alignment = .leading
        rest.spacing = 1
        rest.edgeInsets = NSEdgeInsets(top: 0, left: 138, bottom: 0, right: 0)
        let row = NSStackView(views: [line, rest])
        row.orientation = .vertical
        row.alignment = .leading
        row.spacing = 3
        page.addArrangedSubview(row)
    }

    private func addColor(_ name: String, _ color: ThemeColor) {
        let keys = SkinCatalog.ownKeys(for: color)
        guard !keys.isEmpty else {
            let swatch = Swatch(), hex = NSTextField(labelWithString: ""), why = small("", wraps: true)
            addRow(name, [swatch, hex], [why])
            updates.append { [weak self] in
                guard let theme = self?.devKit.explained else { return }
                swatch.color = theme.theme[color]
                hex.stringValue = theme.theme[color].hexText
                why.stringValue = theme.origins[color] == .base ? "Always the app's own colour. A skin cannot set this one."
                    : "Calculated from the page and text colours. A skin cannot set this one."
            }
            return
        }
        let well = ColorWell(), hex = ValueField(), source = LinkButton(), also = small("", wraps: true)
        well.widthAnchor.constraint(equalToConstant: 44).isActive = true
        hex.widthAnchor.constraint(equalToConstant: 84).isActive = true
        well.onChange = { [weak self] in self?.devKit.setColor(color, to: $0) }
        hex.isValid = { SkinIni.color(from: $0) != nil }
        hex.onCommit = { [weak self] in if let value = SkinIni.color(from: $0) { self?.devKit.setColor(color, to: value) } }
        addRow(name, [well, hex], [source, also])
        updates.append { [weak self] in
            guard let self, let explained = self.devKit.explained else { return }
            let value = explained.theme[color]
            well.show(value)
            hex.show(value.hexText)
            let set = keys.first { self.devKit.value(of: $0) != nil }
            if case .key(let key) = explained.origins[color] {
                source.show(self.place(key)) { [weak self] in self?.reveal(key) }
                let others = SkinCatalog.names(of: explained.colors(from: key)).filter { $0 != SkinCatalog.name(of: color) }
                also.stringValue = others.isEmpty ? "" : "also colours: " + others.joined(separator: ", ")
            } else if let set {
                source.show(self.place(set)) { [weak self] in self?.reveal(set) }
                also.stringValue = "Set, but not used. The problems below say why."
            } else {
                source.show("", action: nil)
                also.stringValue = explained.origins[color] == .base ? "Not set: the app's own colour" : "Not set: follows other colours"
            }
            source.isHidden = source.title.isEmpty
            also.isHidden = also.stringValue.isEmpty
        }
    }

    private func place(_ key: SkinKeyRef) -> String { "\(devKit.project?.fileName(for: key.file) ?? key.file.rawValue), \(key.name)" }

    private func reveal(_ key: SkinKeyRef) {
        guard let project = devKit.project, let text = project.texts[key.file],
              let entry = SkinIni.entries(in: text).first(where: { $0.key.lowercased() == key.name.lowercased() }) else { return }
        ToolsWindowController.shared.reveal(file: project.fileName(for: key.file), range: entry.keyRange)
    }

    private func addSetting(_ ref: SkinKeyRef) {
        guard let key = SkinCatalog.key(ref) else { return }
        let source = LinkButton(), hint = small("")
        func set(_ value: String) { devKit.setValue(ref, to: value) }
        switch key.kind {
        case .number(let range):
            let field = ValueField(), stepper = NSStepper()
            field.widthAnchor.constraint(equalToConstant: 60).isActive = true
            field.placeholderString = key.standard
            field.isValid = { $0.isEmpty || Int($0).map(range.contains) ?? false }
            field.onCommit = set
            stepper.minValue = Double(range.lowerBound)
            stepper.maxValue = Double(range.upperBound)
            stepper.valueWraps = false
            let target = ActionTarget { set(String(stepper.integerValue)) }
            stepper.target = target
            stepper.action = #selector(ActionTarget.run)
            hint.stringValue = "\(range.lowerBound) to \(range.upperBound)"
            addRow(key.summary, [field, stepper, hint], [source])
            updates.append { [weak self] in
                _ = target
                let value = self?.devKit.value(of: ref) ?? ""
                field.show(value)
                stepper.integerValue = Int(value) ?? Int(key.standard ?? "") ?? 0
            }
        case .choice, .font:
            let menu = NSPopUpButton()
            menu.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
            var values: [String]
            if case .choice(let choices) = key.kind { values = choices } else { values = NSFontManager.shared.availableFontFamilies.filter { !$0.hasPrefix(".") } }
            let target = ActionTarget { set(menu.indexOfSelectedItem == 0 ? "" : menu.titleOfSelectedItem ?? "") }
            menu.target = target
            menu.action = #selector(ActionTarget.run)
            addRow(key.summary, [menu], [source])
            menu.addItem(withTitle: key.standard.map { "Usual (\($0))" } ?? "Usual")
            menu.addItems(withTitles: values)
            updates.append { [weak self] in
                _ = target
                let value = self?.devKit.value(of: ref) ?? ""
                if value.isEmpty { menu.selectItem(at: 0); return }
                // A value that is not in the list is shown as it is written; the problems say what is wrong with it.
                if !values.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) { values.append(value); menu.addItem(withTitle: value) }
                menu.selectItem(at: 1 + (values.firstIndex { $0.caseInsensitiveCompare(value) == .orderedSame } ?? 0))
            }
        case .text, .color:
            let field = ValueField()
            field.widthAnchor.constraint(equalToConstant: 200).isActive = true
            field.onCommit = set
            addRow(key.summary, [field], [source])
            updates.append { [weak self] in field.show(self?.devKit.value(of: ref) ?? "") }
        }
        updates.append { [weak self] in
            guard let self else { return }
            let isSet = self.devKit.value(of: ref) != nil
            source.show(isSet ? self.place(ref) : "", action: isSet ? { [weak self] in self?.reveal(ref) } : nil)
            source.isHidden = !isSet
        }
    }

    // MARK: pictures

    private func describe(_ file: String) -> String {
        guard let project = devKit.project else { return file }
        guard let data = project.files[file], let pixels = file.lowercased().hasPrefix("art-") ? ImageInfo.size(of: data) : BMPInfo.size(of: data) else { return "\(file), not readable" }
        return "\(file), \(pixels.width) × \(pixels.height)"
    }

    /// A picture that is used as a whole.
    private func addPictureFile(_ known: String) {
        if let file = fileName(known) {
            let link = LinkButton()
            link.show(describe(file)) { ToolsWindowController.shared.reveal(file: file, range: nil) }
            addRow("Picture", [link], [])
        } else {
            addRow("Picture", [small("No \(known) in this skin")], [])
        }
    }

    private func addPictureSlot(_ slot: ArtCorner, _ info: PartInfo) {
        if let file = info.pictures.compactMap(fileName).first {
            let link = LinkButton(), state = small("", wraps: true)
            link.show(describe(file)) { ToolsWindowController.shared.reveal(file: file, range: nil) }
            addRow("Picture", [link], [state])
            updates.append { [weak self] in
                guard let self else { return }
                if !SkinStore.shared.showsArt { state.stringValue = "Pictures are switched off in View > Skins > Show Skin Art." } else {
                    switch self.devKit.art[slot] {
                    case .shown: state.stringValue = Inspect.shared.isOn ? "Shown. Drag it in the preview to move it." : "Shown"
                    case .tooSmall: state.stringValue = "Hidden: the preview window is too small for it."
                    case .overlaps(let other): state.stringValue = "Hidden: it would cover the \(SkinCatalog.pictureName(other).lowercased())."
                    case nil: state.stringValue = "Not shown"
                    }
                }
            }
        } else {
            let target = ActionTarget { [weak self] in self?.devKit.addPicture(to: slot) }
            let button = NSButton(title: "Add Picture…", target: target, action: #selector(ActionTarget.run))
            addRow("Picture", [button], [small("PNG or BMP, up to \(SkinPackage.maxArtDimension) × \(SkinPackage.maxArtDimension)")])
            updates.append { _ = target }
        }
    }

    private func addSprite(_ sprite: PartSprite) {
        guard let file = fileName(sprite.file), let data = devKit.project?.files[file], let pixels = BMPInfo.size(of: data),
              pixels.width <= SkinPackage.maxBitmapDimension, pixels.height <= SkinPackage.maxBitmapDimension, sprite.rect.fits(in: pixels),
              let source = CGImageSourceCreateWithData(data as CFData, nil), let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let image = sheet.cropping(to: CGRect(x: sprite.rect.x, y: sprite.rect.y, width: sprite.rect.width, height: sprite.rect.height)) else { return }
        let r = sprite.rect, zoom = max(1, min(4, 180 / max(1, r.width), 90 / max(1, r.height)))
        addRow(sprite.label, [CutOut(image, zoom: zoom)], [small("\(file), \(r.width) × \(r.height) at \(r.x), \(r.y)")])
    }

    // MARK: checks

    /// For the debug hook: types into a field and stays in it.
    func startTyping(_ label: String, _ value: String) {
        guard let field = fields.first(where: { $0.accessibilityLabel() == label }) else { return }
        window?.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
        (field.currentEditor() as? NSTextView)?.insertText(value, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// For the debug hook: puts a value into the control with this label as if it had been typed or chosen, and says what is in it.
    func use(_ label: String, _ value: String) -> String {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let controls = all(page).filter { $0.accessibilityLabel() == label }
        if let field = controls.first(where: { $0 is ValueField }) as? ValueField {
            field.stringValue = value
            field.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            field.commit()
            return field.isWrong ? "wrong" : "ok"
        }
        if let menu = controls.first(where: { $0 is NSPopUpButton }) as? NSPopUpButton {
            menu.selectItem(withTitle: value)
            menu.sendAction(menu.action, to: menu.target)
            return menu.titleOfSelectedItem ?? "nothing"
        }
        if let button = controls.first(where: { $0 is NSButton && !($0 is LinkButton) }) as? NSButton {
            button.performClick(nil)
            return "pressed"
        }
        return "no control \(label)"
    }
}

// MARK: controls

/// Keeps a closure as the target of a control.
private final class ActionTarget: NSObject {
    private let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
}

/// A field that checks what is typed and reports it on Return or when it is left. A wrong value is red and changes nothing.
private final class ValueField: NSTextField, NSTextFieldDelegate {
    var isValid: (String) -> Bool = { _ in true }
    var onCommit: ((String) -> Void)?
    private var shown = ""
    private(set) var isWrong = false { didSet { textColor = isWrong ? .systemRed : .labelColor } }

    init() {
        super.init(frame: .zero)
        delegate = self
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingTail
        cell?.isScrollable = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows the project's value, unless something else is being typed.
    func show(_ value: String) {
        if currentEditor() != nil, stringValue != shown { return }
        shown = value
        if stringValue != value { stringValue = value }
        isWrong = false
    }

    private var typed: String { stringValue.trimmingCharacters(in: .whitespaces) }

    var isPending: Bool { currentEditor() != nil && typed != shown }

    func controlTextDidChange(_ notification: Notification) { isWrong = !isValid(typed) }
    func controlTextDidEndEditing(_ notification: Notification) { commit() }

    func commit() {
        guard typed != shown else { return }
        isWrong = !isValid(typed)
        guard !isWrong else { return }
        shown = typed
        onCommit?(typed)
    }
}

private final class ColorWell: NSColorWell {
    var onChange: ((RGB) -> Void)?
    private var shown: RGB?

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 44, height: 24))
        supportsAlpha = false
        target = self
        action = #selector(picked)
        heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ value: RGB) {
        guard value != shown else { return }
        shown = value
        // While the colour panel is open on this well it already has the colour, more exactly.
        if !isActive || RGB(color) != value { color = value.nsColor }
    }

    @objc private func picked() {
        guard let value = RGB(color), value != shown else { return }
        shown = value
        onChange?(value)
    }
}

private extension RGB {
    init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ x: CGFloat) -> UInt32 { UInt32((min(max(x, 0), 1) * 255).rounded()) }
        self.init(hex: byte(c.redComponent) << 16 | byte(c.greenComponent) << 8 | byte(c.blueComponent))
    }
}

private final class Swatch: NSView {
    var color = RGB(hex: 0) { didSet { needsDisplay = true } }
    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 16) }
    override func draw(_ dirtyRect: NSRect) {
        color.nsColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5)).stroke()
    }
}

/// Text that goes somewhere when it is clicked.
private final class LinkButton: NSButton {
    private var onClick: (() -> Void)?

    init() {
        super.init(frame: .zero)
        isBordered = false
        font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        contentTintColor = .linkColor
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(clicked)
        widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ text: String, action: (() -> Void)?) {
        if title != text { title = text }
        onClick = action
    }

    @objc private func clicked() { onClick?() }
}

/// A piece of a picture, enlarged without smoothing.
private final class CutOut: NSView {
    private let image: CGImage, zoom: Int
    init(_ image: CGImage, zoom: Int) { self.image = image; self.zoom = zoom; super.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var intrinsicContentSize: NSSize { NSSize(width: image.width * zoom, height: image.height * zoom) }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(origin: .zero, size: intrinsicContentSize))
    }
}
#endif

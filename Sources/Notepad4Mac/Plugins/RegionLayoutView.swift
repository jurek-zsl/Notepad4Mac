import AppKit
import NotepadCore

/// The area around the editor where plugin panels live: a thin activity bar on the left, sidebars left and right, and panels
/// above and below the editor. Sizes are dragged at the dividers and remembered. With no panels the editor fills the view and
/// this view adds nothing.
final class RegionLayoutView: NSView {
    /// The editor goes in here.
    let center = NSView()

    private static let gap: CGFloat = 4
    private static let sizesKey = "pluginRegionSizes"
    private static let activityWidth: CGFloat = 40
    private static let headerHeight: CGFloat = 24

    private let activity = ActivityStripView()
    private var hosts: [Region: RegionHostView] = [:]
    private var sizes: [String: CGFloat] = (UserDefaults.standard.dictionary(forKey: sizesKey) as? [String: Double])?.mapValues { CGFloat($0) } ?? [:]
    private var selected: [Region: String] = [:]
    private var leftCollapsed = false
    private var states: [String: PanelUIState] = [:]
    private var drag: (region: Region, startX: CGFloat, startY: CGFloat, startSize: CGFloat)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        center.translatesAutoresizingMaskIntoConstraints = true
        addSubview(center)
        addSubview(activity)
        activity.onPick = { [weak self] key in self?.pickFromActivity(key) }
        for name in [Notification.Name.pluginPanelsDidChange, .themeDidChange, .pluginsDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: what is shown

    private struct Plan {
        var activity: [PanelSpec] = []
        var candidates: [Region: [PanelSpec]] = [:]
        func visible(_ r: Region) -> Bool { !(candidates[r] ?? []).isEmpty }
    }

    private func key(_ p: PanelSpec) -> String { "\(p.pluginID)/\(p.id)" }

    private func plan() -> Plan {
        let manager = PluginManager.shared, model = manager.layout
        var p = Plan()
        func shown(_ list: [PanelSpec]) -> [PanelSpec] { list.filter { !manager.isPanelHidden($0) } }
        if model.isVisible(.activityBar) { p.activity = shown(model.panels(in: .activityBar)) }
        for r in [Region.left, .right, .bottom, .top] where model.isVisible(r) {
            p.candidates[r] = shown((r == .left ? model.panels(in: .activityBar) : []) + model.panels(in: r))
        }
        return p
    }

    private func pickFromActivity(_ key: String) {
        if selected[.left] == key { leftCollapsed.toggle() } else { selected[.left] = key; leftCollapsed = false }
        refresh()
    }

    /// A plugin showed a panel: it becomes the one its region displays.
    @objc private func changed(_ note: Notification) {
        if let wanted = note.userInfo?["reveal"] as? String {
            let plan = plan()
            for (region, list) in plan.candidates where list.contains(where: { key($0) == wanted }) {
                selected[region] = wanted
                if region == .left { leftCollapsed = false }
            }
        }
        refresh()
    }

    @objc func refresh() {
        let plan = plan()
        activity.set(panels: plan.activity, selected: leftCollapsed ? nil : (selected[.left] ?? plan.candidates[.left]?.first.map(key)),
                     palette: PanelPalette.make(for: .activityBar), folderFor: { PluginManager.shared.pluginFolder($0) })
        activity.isHidden = plan.activity.isEmpty
        for region in [Region.left, .right, .bottom, .top] {
            let list = plan.candidates[region] ?? []
            let show = !list.isEmpty && !(region == .left && leftCollapsed && !plan.activity.isEmpty)
            guard show else { hosts[region]?.isHidden = true; continue }
            let host = hosts[region] ?? makeHost(region)
            host.isHidden = false
            let current = list.first { key($0) == selected[region] } ?? list[0]
            selected[region] = key(current)
            host.show(panels: list, current: current, palette: PanelPalette.make(for: region),
                      state: states[key(current)] ?? { let s = PanelUIState(); states[key(current)] = s; return s }(),
                      pick: { [weak self] k in self?.selected[region] = k; self?.refresh() })
        }
        let live = Set(PluginManager.shared.layout.panels.map(key))
        states = states.filter { live.contains($0.key) }
        needsLayout = true
        needsDisplay = true
    }

    private func makeHost(_ region: Region) -> RegionHostView {
        let host = RegionHostView(region: region)
        host.translatesAutoresizingMaskIntoConstraints = true
        addSubview(host)
        hosts[region] = host
        return host
    }

    // MARK: frames

    private func size(_ region: Region, available: CGFloat) -> CGFloat {
        if let asked = PluginManager.shared.layout.sizes[region].map({ CGFloat($0) }) {
            return asked <= 1 ? (available * asked).rounded() : min(asked, available)
        }
        let defaults: [Region: CGFloat] = [.left: 240, .right: 280, .bottom: 180, .top: 120]
        return min(max(sizes[region.rawValue] ?? defaults[region] ?? 200, 100), max(100, available * 0.6))
    }

    private static func textView(in view: NSView) -> NSTextView? {
        (view as? NSTextView) ?? view.subviews.lazy.compactMap(textView).first
    }

    private func visible(_ r: Region) -> Bool { hosts[r].map { !$0.isHidden } ?? false }

    private var regionFrames: [Region: NSRect] = [:]

    override func layout() {
        super.layout()
        let w = bounds.width, h = bounds.height, gap = Self.gap
        var x: CGFloat = 0
        regionFrames = [:]
        if !activity.isHidden { activity.frame = NSRect(x: 0, y: 0, width: Self.activityWidth, height: h); x = Self.activityWidth } else { activity.frame = .zero }
        if visible(.left) {
            let lw = size(.left, available: w)
            regionFrames[.left] = NSRect(x: x, y: 0, width: lw, height: h)
            x += lw + gap
        }
        var right: CGFloat = w
        if visible(.right) {
            let rw = size(.right, available: w)
            regionFrames[.right] = NSRect(x: w - rw, y: 0, width: rw, height: h)
            right = w - rw - gap
        }
        let cw = max(0, right - x)
        var top: CGFloat = 0, bottom = h
        if visible(.top) {
            let th = size(.top, available: h)
            regionFrames[.top] = NSRect(x: x, y: 0, width: cw, height: th)
            top = th + gap
        }
        if visible(.bottom) {
            let bh = size(.bottom, available: h)
            regionFrames[.bottom] = NSRect(x: x, y: h - bh, width: cw, height: bh)
            bottom = h - bh - gap
        }
        center.frame = NSRect(x: x, y: top, width: cw, height: max(0, bottom - top))
        // A panel that takes the whole window hides the editor, and what is typed must not go into text nobody sees.
        let covered = cw < 1 || bottom - top < 1
        if covered != center.isHidden, w > 0, h > 0 {
            center.isHidden = covered
            if !covered, let text = Self.textView(in: center) { window?.makeFirstResponder(text) }
        }
        for (region, host) in hosts { if let f = regionFrames[region] { host.frame = f } }
        window?.invalidateCursorRects(for: self)
    }

    /// The strip between a region and the editor that can be dragged.
    private func dividerRect(_ region: Region) -> NSRect? {
        guard let f = regionFrames[region] else { return nil }
        let g = Self.gap
        switch region {
        case .left: return NSRect(x: f.maxX, y: f.minY, width: g, height: f.height)
        case .right: return NSRect(x: f.minX - g, y: f.minY, width: g, height: f.height)
        case .top: return NSRect(x: f.minX, y: f.maxY, width: f.width, height: g)
        case .bottom: return NSRect(x: f.minX, y: f.minY - g, width: f.width, height: g)
        case .activityBar: return nil
        }
    }

    override func resetCursorRects() {
        for region in [Region.left, .right] { if let r = dividerRect(region) { addCursorRect(r, cursor: .resizeLeftRight) } }
        for region in [Region.top, .bottom] { if let r = dividerRect(region) { addCursorRect(r, cursor: .resizeUpDown) } }
    }

    override func draw(_ dirtyRect: NSRect) {
        let theme = AppearanceManager.shared.theme
        theme.page.nsColor.setFill()
        bounds.fill()
        for region in [Region.left, .right, .top, .bottom] {
            guard let r = dividerRect(region) else { continue }
            Crisp.fill(r, theme.border.nsColor)
        }
    }

    // MARK: dragging dividers

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        for region in [Region.left, .right, .top, .bottom] where dividerRect(region)?.insetBy(dx: -2, dy: -2).contains(p) == true {
            drag = (region, p.x, p.y, regionFrames[region].map { region == .left || region == .right ? $0.width : $0.height } ?? 0)
            return
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let d = drag else { return }
        PluginManager.shared.dropRegionSize(d.region)      // from here on the size is the user's
        let p = convert(event.locationInWindow, from: nil)
        let delta: CGFloat
        switch d.region {
        case .left: delta = p.x - d.startX
        case .right: delta = d.startX - p.x
        case .top: delta = p.y - d.startY
        default: delta = d.startY - p.y
        }
        sizes[d.region.rawValue] = d.startSize + delta
        needsLayout = true
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        drag = nil
        UserDefaults.standard.set(sizes.mapValues { Double($0) }, forKey: Self.sizesKey)
    }
}

/// One region: a header (the panel's title, or tabs when several panels share the region) over the rendered view tree.
final class RegionHostView: NSView {
    let region: Region
    private let header = PanelHeaderView()
    private let content = NSView()
    private var rendered: (spec: PanelSpec, themeStamp: String)?
    private var palette = PanelPalette.make(for: .left)

    init(region: Region) {
        self.region = region
        super.init(frame: .zero)
        addSubview(header)
        addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = true
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        header.frame = NSRect(x: 0, y: 0, width: bounds.width, height: 24)
        content.frame = NSRect(x: 0, y: 24, width: bounds.width, height: max(0, bounds.height - 24))
    }

    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill()
        bounds.fill()
    }

    func show(panels: [PanelSpec], current: PanelSpec, palette: PanelPalette, state: PanelUIState, pick: @escaping (String) -> Void) {
        self.palette = palette
        header.set(panels: panels, current: current, palette: palette, pick: pick)
        let stamp = "\(palette.background)\(palette.text)\(palette.selection)"
        if let rendered, rendered.spec == current, rendered.themeStamp == stamp { return }
        if let rendered, rendered.themeStamp == stamp, rendered.spec.id == current.id, rendered.spec.pluginID == current.pluginID, current.view.containsHTML,
           rendered.spec.view.shape == current.view.shape {
            // Only the web pages are different: change them where they are, so the reader's place is kept.
            let views = Self.all(PanelWebView.self, in: content), pages = current.view.pages
            if views.count == pages.count {
                self.rendered = (current, stamp)
                for (view, page) in zip(views, pages) { view.update(html: page.html, place: page.place) }
                return
            }
        }
        rendered = (current, stamp)

        // Keep the cursor where it was if a text field in this panel is being typed in.
        var focusedID: String?
        if let field = window?.firstResponder as? NSText, let owner = field.delegate as? PanelInput, owner.isDescendant(of: content) { focusedID = owner.nodeID }
        content.subviews.forEach { $0.removeFromSuperview() }
        let manager = PluginManager.shared
        let plugin = current.pluginID, panel = current.id
        let context = PanelContext(palette: palette, folder: manager.pluginFolder(plugin), allowsHTML: manager.pluginAllowsHTML(plugin),
                                   mayRead: { PluginManager.shared.plugin(plugin, mayRead: $0) }, state: state) { node, kind, value in
            PluginManager.shared.panelEvent(plugin: plugin, panel: panel, node: node, kind: kind, value: value)
        }
        let view = ViewTreeRenderer.render(current.view, context)
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: content.topAnchor), view.leadingAnchor.constraint(equalTo: content.leadingAnchor),
                                     view.trailingAnchor.constraint(equalTo: content.trailingAnchor), view.bottomAnchor.constraint(equalTo: content.bottomAnchor)])
        needsDisplay = true
        if let focusedID, let input = Self.find(PanelInput.self, in: content, where: { $0.nodeID == focusedID }) {
            DispatchQueue.main.async { [weak input] in
                guard let input, let window = input.window else { return }
                window.makeFirstResponder(input)
                (window.fieldEditor(false, for: input) as? NSTextView)?.setSelectedRange(NSRange(location: input.stringValue.utf16.count, length: 0))
            }
        }
    }

    private static func all<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        view.subviews.flatMap { ($0 as? T).map { [$0] } ?? all(type, in: $0) }
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView, where match: (T) -> Bool) -> T? {
        if let v = view as? T, match(v) { return v }
        for sub in view.subviews { if let hit = find(type, in: sub, where: match) { return hit } }
        return nil
    }
}

private final class PanelHeaderView: NSView {
    private var panels: [PanelSpec] = []
    private var current: PanelSpec?
    private var palette = PanelPalette.make(for: .left)
    private var pick: ((String) -> Void)?
    private var rects: [(NSRect, String)] = []
    override var isFlipped: Bool { true }

    func set(panels: [PanelSpec], current: PanelSpec, palette: PanelPalette, pick: @escaping (String) -> Void) {
        self.panels = panels; self.current = current; self.palette = palette; self.pick = pick
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill()
        bounds.fill()
        rects = []
        var x: CGFloat = 8
        for p in panels {
            let on = p.id == current?.id && p.pluginID == current?.pluginID
            let attrs: [NSAttributedString.Key: Any] = [.font: on ? NSFont.boldSystemFont(ofSize: 11) : SkinFont.interface(11), .foregroundColor: on ? palette.text : palette.dim]
            let title = p.title.uppercased()
            let size = (title as NSString).size(withAttributes: attrs)
            (title as NSString).draw(at: NSPoint(x: x, y: ((bounds.height - size.height) / 2).rounded()), withAttributes: attrs)
            if on, panels.count > 1 { Crisp.fill(NSRect(x: x, y: bounds.height - 2, width: size.width, height: 2), palette.accent) }
            rects.append((NSRect(x: x - 4, y: 0, width: size.width + 8, height: bounds.height), "\(p.pluginID)/\(p.id)"))
            x += size.width + 16
        }
        Crisp.fill(NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1), palette.border)
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let hit = rects.first(where: { $0.0.contains(p) }) { pick?(hit.1) }
    }
}

/// The icon strip: one square per `activityBar` panel; the chosen one is what the left sidebar shows.
final class ActivityStripView: NSView {
    var onPick: ((String) -> Void)?
    private var panels: [PanelSpec] = []
    private var selected: String?
    private var palette = PanelPalette.make(for: .activityBar)
    private var folderFor: (String) -> URL? = { _ in nil }
    override var isFlipped: Bool { true }

    func set(panels: [PanelSpec], selected: String?, palette: PanelPalette, folderFor: @escaping (String) -> URL?) {
        self.panels = panels; self.selected = selected; self.palette = palette; self.folderFor = folderFor
        needsDisplay = true
    }

    private func rect(_ i: Int) -> NSRect { NSRect(x: 0, y: CGFloat(i) * 40, width: bounds.width, height: 40) }

    override func draw(_ dirtyRect: NSRect) {
        palette.background.setFill()
        bounds.fill()
        for (i, p) in panels.enumerated() {
            let r = rect(i), on = "\(p.pluginID)/\(p.id)" == selected
            if on { Crisp.fill(NSRect(x: r.minX, y: r.minY + 6, width: 2, height: r.height - 12), palette.accent) }
            if let icon = panelIcon(p.icon, folder: folderFor(p.pluginID)) {
                icon.isTemplate = true
                let box = NSRect(x: r.midX - 10, y: r.midY - 10, width: 20, height: 20)
                let tinted = icon.copy() as? NSImage ?? icon
                tinted.lockFocus()
                (on ? palette.text : palette.dim).set()
                NSRect(origin: .zero, size: tinted.size).fill(using: .sourceAtop)
                tinted.unlockFocus()
                tinted.draw(in: box)
            } else {
                let letter = String(p.title.prefix(1)).uppercased()
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 15), .foregroundColor: on ? palette.text : palette.dim]
                let s = (letter as NSString).size(withAttributes: attrs)
                (letter as NSString).draw(at: NSPoint(x: (r.midX - s.width / 2).rounded(), y: (r.midY - s.height / 2).rounded()), withAttributes: attrs)
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let i = panels.indices.first(where: { rect($0).contains(p) }) { onPick?("\(panels[i].pluginID)/\(panels[i].id)") }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        toolTip = nil
    }

    override func mouseMoved(with event: NSEvent) {}

    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); window?.acceptsMouseMovedEvents = window?.acceptsMouseMovedEvents ?? false }
}

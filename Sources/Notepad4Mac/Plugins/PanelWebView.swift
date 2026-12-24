import AppKit
import NotepadCore
import UniformTypeIdentifiers
import WebKit

/// A web view for `html` nodes (needs `ui:html`). WebKit is only touched here. The page cannot run scripts, cannot load anything
/// from the network and cannot navigate away: a plugin without `network` must not reach the internet through a picture or a link.
/// A link to a place in the page scrolls there; one the reader clicks is given to `onLink`. With a `base` folder the page may show
/// pictures from this Mac that the plugin could read itself.
final class PanelWebView: NSView {
    var onLink: ((String) -> Void)?
    private var web: WKWebView?
    private var html: String
    private var place: String?
    private var loaded = false
    private var loading = ""

    private let base: URL?
    private let dark: Bool
    private let files: PictureFiles

    init(html: String, place: String? = nil, base: String? = nil, dark: Bool = false, mayRead: @escaping (String) -> Bool = { _ in false }) {
        self.html = html
        self.place = place
        self.dark = dark
        self.base = base.flatMap { PictureFiles.address(of: URL(fileURLWithPath: $0, isDirectory: true)) }
        files = PictureFiles(mayRead: mayRead)
        super.init(frame: .zero)
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "Notepad4Mac.panel.noNetwork", encodedContentRuleList: ViewNode.noNetworkRules) { [weak self] list, _ in
            DispatchQueue.main.async { self?.start(blocking: list) }
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func start(blocking list: WKContentRuleList?) {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        if let list { config.userContentController.add(list) }
        config.setURLSchemeHandler(files, forURLScheme: PictureFiles.scheme)
        let view = WKWebView(frame: bounds, configuration: config)
        view.autoresizingMask = [.width, .height]
        view.navigationDelegate = self
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)      // what `prefers-color-scheme` tells the page
        view.setValue(false, forKey: "drawsBackground")
        addSubview(view)
        web = view
        // Without a rule list nothing is loaded at all, rather than a page that could reach the network.
        loading = html
        if list != nil { view.loadHTMLString(html, baseURL: base) }
    }

    /// Shows a new version of the page where the old one was, so the reader's place is kept and nothing flashes.
    func update(html: String, place: String?) {
        let changed = html != self.html, moved = place != self.place
        self.html = html
        self.place = place
        guard loaded else { return }       // still loading: `didFinish` brings it up to date
        if changed { run(Self.replace, html) }
        if moved || changed && place != nil { showPlace(smooth: !changed) }
    }

    /// Changes only the parts of the body that differ, so pictures do not flicker and what the reader opened stays open.
    private static let replace = """
        const next = new DOMParser().parseFromString(value, 'text/html');
        if (document.head.innerHTML !== next.head.innerHTML) document.head.innerHTML = next.head.innerHTML;
        const change = (now, then) => {
            const a = [...now.childNodes], b = [...then.childNodes];
            let start = 0, end = 0;
            const same = (x, y) => x.isEqualNode(y);
            while (start < a.length && start < b.length && same(a[start], b[start])) start++;
            while (end < a.length - start && end < b.length - start && same(a[a.length - 1 - end], b[b.length - 1 - end])) end++;
            const x = a.slice(start, a.length - end), y = b.slice(start, b.length - end);
            if (x.length === 1 && y.length === 1 && x[0].nodeType === 1 && x[0].tagName === y[0].tagName) {
                for (const old of [...x[0].attributes]) if (!y[0].hasAttribute(old.name)) x[0].removeAttribute(old.name);
                for (const one of y[0].attributes) if (x[0].getAttribute(one.name) !== one.value) x[0].setAttribute(one.name, one.value);
                return change(x[0], y[0]);
            }
            const after = a[a.length - end] || null;
            x.forEach(n => n.remove());
            y.forEach(n => now.insertBefore(n, after));
        };
        change(document.body, next.body);
        """

    private func showPlace(smooth: Bool) {
        guard let place else { return }
        run("""
            const at = document.getElementById(value); if (!at) return;
            const box = at.getBoundingClientRect();
            if (box.top < 0 || box.bottom > innerHeight) scrollBy({ top: box.top - innerHeight / 3, behavior: \(smooth ? "'smooth'" : "'instant'") });
            """, place)
    }

    /// The app's own script, in a world of its own. The page's scripts stay off.
    private func run(_ script: String, _ value: String) {
        web?.callAsyncJavaScript(script, arguments: ["value": value], in: nil, in: .defaultClient, completionHandler: nil)
    }
}

extension PanelWebView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url?.absoluteString ?? "", page = base?.absoluteString ?? "about:blank"
        let own = url == page || url.isEmpty
        if navigationAction.navigationType == .linkActivated {
            let inPage = url.hasPrefix(page + "#")
            decisionHandler(inPage ? .allow : .cancel)
            if !own, !inPage { onLink?(base != nil && navigationAction.request.url?.scheme == PictureFiles.scheme ? navigationAction.request.url!.path : url) }
            return
        }
        decisionHandler(navigationAction.navigationType == .other && own ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !loaded else { return }
        loaded = true
        if loading != html { run(Self.replace, html) }
        showPlace(smooth: false)
    }
}

/// Gives a panel's page the pictures it asks for from this Mac. Anything that is not a picture is refused.
final class PictureFiles: NSObject, WKURLSchemeHandler {
    static let scheme = "n4m-file"
    private static let maxSize = 32 * 1024 * 1024
    private let mayRead: (String) -> Bool
    private var running: Set<ObjectIdentifier> = []

    init(mayRead: @escaping (String) -> Bool) { self.mayRead = mayRead }

    static func address(of file: URL) -> URL? {
        var parts = URLComponents(url: file, resolvingAgainstBaseURL: false)
        parts?.scheme = scheme
        return parts?.url
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let id = ObjectIdentifier(task)
        guard let url = task.request.url, let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image), mayRead(url.path) else {
            return task.didFailWithError(URLError(.noPermissionsToReadFile))
        }
        running.insert(id)
        let file = URL(fileURLWithPath: url.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            let data = size <= Self.maxSize ? try? Data(contentsOf: file) : nil
            DispatchQueue.main.async { [weak self] in
                guard let self, self.running.remove(id) != nil else { return }      // stopped meanwhile
                guard let data else { return task.didFailWithError(URLError(.fileDoesNotExist)) }
                task.didReceive(URLResponse(url: url, mimeType: type.preferredMIMEType, expectedContentLength: data.count, textEncodingName: nil))
                task.didReceive(data)
                task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) { running.remove(ObjectIdentifier(task)) }
}

extension NSColor {
    var isDark: Bool { (usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5 }
}

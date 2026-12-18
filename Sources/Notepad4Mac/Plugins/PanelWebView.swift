import AppKit
import WebKit

/// A web view for `html` nodes (needs `ui:html`). WebKit is only touched here. The page cannot run scripts, cannot load anything
/// from the network and cannot navigate away: a plugin without `network` must not reach the internet through a picture or a link.
final class PanelWebView: NSView {
    private var web: WKWebView?
    private let html: String

    init(html: String) {
        self.html = html
        super.init(frame: .zero)
        let rules = #"[{"trigger":{"url-filter":"^(https?|wss?|ftp)://"},"action":{"type":"block"}}]"#
        WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "Notepad4Mac.panel.noNetwork", encodedContentRuleList: rules) { [weak self] list, _ in
            DispatchQueue.main.async { self?.start(blocking: list) }
        }
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    private func start(blocking list: WKContentRuleList?) {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        if let list { config.userContentController.add(list) }
        let view = WKWebView(frame: bounds, configuration: config)
        view.autoresizingMask = [.width, .height]
        view.navigationDelegate = self
        view.setValue(false, forKey: "drawsBackground")
        addSubview(view)
        web = view
        // Without a rule list nothing is loaded at all, rather than a page that could reach the network.
        if list != nil { view.loadHTMLString(html, baseURL: nil) }
    }
}

extension PanelWebView: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url?.absoluteString ?? ""
        decisionHandler(navigationAction.navigationType == .other && (url == "about:blank" || url.isEmpty) ? .allow : .cancel)
    }
}

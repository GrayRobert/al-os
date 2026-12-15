import Cocoa
import WebKit

// The reader pane: a quarantined web view that only ever renders the local document the reader
// builds. It never loads a remote URL. The navigation delegate refuses everything except the
// local render; a clicked link goes back through the reader as a human-named host.
final class ReaderView: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    let urlField: NSTextField
    var onHumanNavigate: ((URL) -> Void)?
    private(set) var rulesReady = false
    var rulesError: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let pagePrefs = WKWebpagePreferences()
        pagePrefs.allowsContentJavaScript = false
        config.defaultWebpagePreferences = pagePrefs
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: config)
        urlField = NSTextField(labelWithString: "")
        super.init()
        webView.navigationDelegate = self
        urlField.lineBreakMode = .byTruncatingMiddle
        urlField.textColor = .secondaryLabelColor
        urlField.font = .systemFont(ofSize: 12)
        // Backstop layer: block every subresource and child document. Enforcement is the reader
        // itself; if the SDK rejects the rules we report it and the layer is simply absent.
        if let path = Bundle.main.path(forResource: "content-rules", ofType: "json"),
           let json = try? String(contentsOfFile: path) {
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "alos-reader",
                                                                    encodedContentRuleList: json) { list, error in
                DispatchQueue.main.async {
                    if let list = list {
                        self.webView.configuration.userContentController.add(list)
                        self.rulesReady = true
                    } else {
                        self.rulesError = error?.localizedDescription ?? "rule list did not compile"
                    }
                }
            }
        } else {
            rulesError = "content-rules.json missing from the bundle"
        }
    }

    func show(page: Page) {
        urlField.stringValue = page.finalURL.absoluteString
        webView.loadHTMLString(renderDocument(for: page), baseURL: nil)
    }

    func showMessage(_ text: String) {
        urlField.stringValue = ""
        let page = Page(finalURL: URL(string: "about:blank")!, title: "", paragraphs: [text], links: [])
        webView.loadHTMLString(renderDocument(for: page), baseURL: nil)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only the local render (about:blank from loadHTMLString) may load. Anything else:
        // refuse, and route genuine link clicks back through the reader.
        let url = navigationAction.request.url
        let isLocalRender = url?.scheme == "about"
        if isLocalRender, navigationAction.targetFrame?.isMainFrame == true {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if navigationAction.navigationType == .linkActivated,
           let url = url, let scheme = url.scheme, scheme == "https" {
            onHumanNavigate?(url)
        }
    }
}

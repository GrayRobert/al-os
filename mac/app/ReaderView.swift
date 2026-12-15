import Cocoa
import WebKit

// The reader pane: a quarantined web view that only ever renders the local document the reader
// builds. It never loads a remote URL. The navigation delegate refuses everything except the
// local render. This fixture build does not make links interactive.
final class ReaderView: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    let urlField: NSTextField
    private var pendingDocument: String?
    private(set) var rulesReady = false
    var rulesError: String?

#if FIXTURE_READER
    var onFixtureRender: ((Error?) -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        onFixtureRender?(nil)
        onFixtureRender = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        onFixtureRender?(error)
        onFixtureRender = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        onFixtureRender?(error)
        onFixtureRender = nil
    }
#endif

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
        // itself; if WebKit rejects the rules we do not render the document.
        if let path = Bundle.main.path(forResource: "content-rules", ofType: "json"),
           let json = try? String(contentsOfFile: path) {
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "alos-reader",
                                                                    encodedContentRuleList: json) { list, error in
                DispatchQueue.main.async {
                    if let list = list {
                        self.webView.configuration.userContentController.add(list)
                        self.rulesReady = true
                        if let html = self.pendingDocument {
                            self.pendingDocument = nil
                            self.webView.loadHTMLString(html, baseURL: nil)
                        }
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
        let html = renderDocument(for: page)
        if rulesReady { webView.loadHTMLString(html, baseURL: nil) }
        else { pendingDocument = html }
    }

    func showMessage(_ text: String) {
        urlField.stringValue = ""
        let page = Page(finalURL: URL(string: "about:blank")!, title: "", paragraphs: [text], links: [])
        let html = renderDocument(for: page)
        if rulesReady { webView.loadHTMLString(html, baseURL: nil) }
        else { pendingDocument = html }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only the local render (about:blank from loadHTMLString) may load.
        let url = navigationAction.request.url
        let isLocalRender = url?.absoluteString == "about:blank"
        if isLocalRender, navigationAction.targetFrame?.isMainFrame == true {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)

    }
}

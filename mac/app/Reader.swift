import Foundation

// The reader: the only part of the window that touches the network. It fetches one Gate-approved
// URL, extracts the text, escapes it, and builds the local document the web view renders. It never
// renders remote HTML and never follows a redirect that widens the path (policy in
// mac/UI-PROTOCOL.md). Failures are final: there is no fallback load.

struct ReaderConfig {
    // Test injection only. The default accepts no network destination.
    // The fixture build explicitly selects the CI loopback aliases.
    var allowPlainHTTP = false
    var allowedHosts: [String] = []
    static let `default` = ReaderConfig()
    static let fixtures = ReaderConfig(allowPlainHTTP: true, allowedHosts: ["fixture-one.test", "fixture-two.test"])

    // This branch is local-fixture-only. Hostnames are mapped to loopback by CI.
    func accepts(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil else { return false }
#if FIXTURE_READER
        return allowPlainHTTP && url.scheme == "http" &&
            Self.fixtures.allowedHosts.contains(url.host ?? "") &&
            [8791, 8792].contains(url.port ?? 0)
#else
        return false
#endif
    }
}

struct Page {
    var finalURL: URL
    var title: String
    var paragraphs: [String]
    var links: [(text: String, url: URL)]
}

enum ReaderError: Error, CustomStringConvertible {
    case badScheme
    case hostNotApproved(String)
    case crossHostRedirect(String)
    case schemeDowngrade(String)
    case tooManyHops
    case badStatus(Int)
    case notText(String)
    case noReadableText
    case fetchFailed(String)

    var description: String {
        switch self {
        case .badScheme: return "only https addresses are allowed"
        case .hostNotApproved(let h): return "host \(h) was not approved for this read"
        case .crossHostRedirect(let h): return "the page tried to send me to another host: \(h). Ask again with that address if it looks right"
        case .schemeDowngrade(let u): return "the page tried to drop to a plain connection: \(u)"
        case .tooManyHops: return "too many redirects (over 3)"
        case .badStatus(let c): return "the site answered with status \(c)"
        case .notText(let t): return "that is not text (\(t))"
        case .noReadableText: return "the page had no readable text"
        case .fetchFailed(let m): return "the read failed: \(m)"
        }
    }
}

final class RedirectGuard: NSObject, URLSessionTaskDelegate {
    let config: ReaderConfig
    var hops = 0
    var lastHost: String

    init(config: ReaderConfig, startHost: String) {
        self.config = config
        self.lastHost = startHost
    }

    func schemeOK(_ url: URL) -> Bool {
        config.accepts(url)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        hops += 1
        guard hops <= 3 else { completionHandler(nil); return }
        guard let url = request.url, let host = url.host else { completionHandler(nil); return }
        // Only an exact-host redirect on an allowed scheme is followed. Anything else stops the
        // load; the error path reports which host tried to widen the path.
        guard schemeOK(url), host == lastHost,
              url.scheme == response.url?.scheme, url.port == response.url?.port else { completionHandler(nil); return }
        completionHandler(request)
    }
}

final class Reader {
    func fetch(_ url: URL, config: ReaderConfig = .default,
               completion: @escaping (Result<Page, ReaderError>) -> Void) {
        guard let scheme = url.scheme, let host = url.host, !host.isEmpty else {
            completion(.failure(.fetchFailed("bad address"))); return
        }
        let guard_ = RedirectGuard(config: config, startHost: host)
        guard scheme == "https" || (config.allowPlainHTTP && scheme == "http") else {
            completion(.failure(.badScheme)); return
        }
        if !config.allowedHosts.isEmpty && !config.allowedHosts.contains(host) {
            completion(.failure(.hostNotApproved(host))); return
        }
        guard config.accepts(url) else {
            completion(.failure(.hostNotApproved(host))); return
        }
        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.httpCookieStorage = nil
        sessionConfig.httpShouldSetCookies = false
        sessionConfig.urlCache = nil
        sessionConfig.urlCredentialStorage = nil
        sessionConfig.timeoutIntervalForResource = 25
        sessionConfig.timeoutIntervalForRequest = 25
        sessionConfig.httpAdditionalHeaders = ["User-Agent": "AL-OS guarded reader"]
        let session = URLSession(configuration: sessionConfig, delegate: guard_, delegateQueue: nil)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let task = session.dataTask(with: request) { data, response, error in
            defer { session.invalidateAndCancel() }
            if let error = error as NSError? {
                completion(.failure(.fetchFailed(error.localizedDescription))); return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(.fetchFailed("no answer"))); return
            }
            // A redirect the guard refused surfaces as the 3xx response itself. Say why it stopped.
            if (300...399).contains(http.statusCode) {
                if guard_.hops > 3 { completion(.failure(.tooManyHops)); return }
                let location = http.value(forHTTPHeaderField: "Location") ?? ""
                let target = URL(string: location, relativeTo: url)?.absoluteURL
                if let target = target, let targetHost = target.host, targetHost != host {
                    completion(.failure(.crossHostRedirect(targetHost))); return
                }
                if let target = target, !(target.scheme == "https" || (config.allowPlainHTTP && target.scheme == "http")) {
                    completion(.failure(.schemeDowngrade(target.absoluteString))); return
                }
                completion(.failure(.fetchFailed("the read was stopped by the redirect policy"))); return
            }
            guard (200...299).contains(http.statusCode) else {
                completion(.failure(.badStatus(http.statusCode))); return
            }
            // Where we landed, and whether a redirect tried to widen the path.
            let finalURL = http.url ?? url
            if let finalHost = finalURL.host, finalHost != host {
                completion(.failure(.crossHostRedirect(finalHost))); return
            }
            if let scheme = finalURL.scheme, scheme != url.scheme {
                completion(.failure(.schemeDowngrade(finalURL.absoluteString))); return
            }
            let type = (http.value(forHTTPHeaderField: "Content-Type") ?? "text/html").lowercased()
            guard type.hasPrefix("text/") || type.hasPrefix("application/xhtml") || type.hasPrefix("application/json") else {
                completion(.failure(.notText(type))); return
            }
            let raw = String(data: data ?? Data(), encoding: .utf8)
                ?? String(data: data ?? Data(), encoding: .isoLatin1) ?? ""
            let page: Page
            if type.hasPrefix("text/html") || type.hasPrefix("application/xhtml") {
                page = extractHTML(raw, finalURL: finalURL)
            } else {
                page = extractPlain(raw, finalURL: finalURL)
            }
            if page.paragraphs.isEmpty && page.title.isEmpty {
                completion(.failure(.noReadableText)); return
            }
            completion(.success(page))
        }
        task.resume()
    }
}

// ---- text extraction: remote HTML never renders; we take its text and build our own document ----

private let blockTags = ["p", "div", "br", "li", "ul", "ol", "tr", "table", "h1", "h2", "h3", "h4",
                         "h5", "h6", "section", "article", "header", "footer", "blockquote", "pre", "hr"]

func decodeEntities(_ s: String) -> String {
    var out = s
    let named: [(String, String)] = [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"),
                                     ("&quot;", "\""), ("&#39;", "'"), ("&#x27;", "'"), ("&apos;", "'")]
    for (entity, replacement) in named { out = out.replacingOccurrences(of: entity, with: replacement) }
    // numeric entities
    if let rx = try? NSRegularExpression(pattern: "&#(x?[0-9a-fA-F]+);") {
        let range = NSRange(out.startIndex..., in: out)
        let matches = rx.matches(in: out, range: range).reversed()
        for m in matches {
            guard let r = Range(m.range(at: 1), in: out) else { continue }
            let token = String(out[r])
            let value: UInt32?
            if token.hasPrefix("x") || token.hasPrefix("X") {
                value = UInt32(token.dropFirst(), radix: 16)
            } else {
                value = UInt32(token)
            }
            if let v = value, let scalar = Unicode.Scalar(v) {
                out.replaceSubrange(Range(m.range, in: out)!, with: String(scalar))
            }
        }
    }
    return out
}

private func replaceMatches(_ pattern: String, in text: String, with replacement: String,
                            options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]) -> String {
    guard let rx = try? NSRegularExpression(pattern: pattern, options: options) else { return text }
    return rx.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                       withTemplate: replacement)
}

func collapseSpaces(_ s: String) -> String {
    s.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
}

func extractHTML(_ html: String, finalURL: URL) -> Page {
    var work = html
    let title: String = {
        guard let rx = try? NSRegularExpression(pattern: "<title[^>]*>(.*?)</title>",
                                                options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let m = rx.firstMatch(in: work, range: NSRange(work.startIndex..., in: work)),
              let r = Range(m.range(at: 1), in: work) else { return "" }
        return collapseSpaces(decodeEntities(String(work[r])))
    }()
    // drop everything that is not prose
    work = replaceMatches("<!--.*?-->", in: work, with: " ")
    work = replaceMatches("<script[^>]*>.*?</script>", in: work, with: " ")
    work = replaceMatches("<style[^>]*>.*?</style>", in: work, with: " ")
    work = replaceMatches("<head[^>]*>.*?</head>", in: work, with: " ")
    work = replaceMatches("<(noscript|template|svg|iframe|frame|object|embed|video|audio)[^>]*>.*?</\\1>",
                          in: work, with: " ")
    // links before tags go: keep the anchor text and the resolved absolute address
    var links: [(String, URL)] = []
    if let rx = try? NSRegularExpression(pattern: "<a\\s[^>]*href\\s*=\\s*[\"']([^\"']+)[\"'][^>]*>(.*?)</a>",
                                         options: [.caseInsensitive, .dotMatchesLineSeparators]) {
        for m in rx.matches(in: work, range: NSRange(work.startIndex..., in: work)) {
            guard let hrefR = Range(m.range(at: 1), in: work), let textR = Range(m.range(at: 2), in: work) else { continue }
            let href = String(work[hrefR])
            let text = collapseSpaces(decodeEntities(replaceMatches("<[^>]+>", in: String(work[textR]), with: " ")))
            guard let resolved = URL(string: href, relativeTo: finalURL)?.absoluteURL,
                  let scheme = resolved.scheme, scheme == "https" || scheme == "http",
                  resolved.host != nil else { continue }
            if text.isEmpty { continue }
            if links.contains(where: { $0.1 == resolved }) { continue }
            if links.count < 50 { links.append((String(text.prefix(120)), resolved)) }
        }
    }
    // block tags become paragraph breaks, the rest of the markup goes
    for tag in blockTags {
        work = replaceMatches("</?\(tag)[^>]*>", in: work, with: "\n")
    }
    work = replaceMatches("<[^>]+>", in: work, with: " ")
    let paragraphs = decodeEntities(work)
        .components(separatedBy: "\n")
        .map(collapseSpaces)
        .filter { !$0.isEmpty }
        .map { String($0.prefix(2000)) }
    return Page(finalURL: finalURL, title: title, paragraphs: paragraphs, links: links)
}

func extractPlain(_ text: String, finalURL: URL) -> Page {
    let paragraphs = text.components(separatedBy: "\n")
        .map(collapseSpaces)
        .filter { !$0.isEmpty }
        .map { String($0.prefix(2000)) }
    return Page(finalURL: finalURL, title: "", paragraphs: paragraphs, links: [])
}

// ---- the local document: our template, our CSS, every remote byte escaped ----

func escapeHTML(_ s: String) -> String {
    s.replacingOccurrences(of: "&", with: "&amp;")
     .replacingOccurrences(of: "<", with: "&lt;")
     .replacingOccurrences(of: ">", with: "&gt;")
     .replacingOccurrences(of: "\"", with: "&quot;")
     .replacingOccurrences(of: "'", with: "&#39;")
}

func renderDocument(for page: Page) -> String {
    var body = ""
    if !page.title.isEmpty { body += "<h1>\(escapeHTML(page.title))</h1>\n" }
    for p in page.paragraphs { body += "<p>\(escapeHTML(p))</p>\n" }
    if !page.links.isEmpty {
        body += "<h2>Links on this page</h2>\n<ul>\n"
        for (text, _) in page.links {
            body += "<li>\(escapeHTML(text))</li>\n"
        }
        body += "</ul>\n"
    }
    return """
    <!DOCTYPE html>
    <html><head><meta charset="utf-8">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
    <style>
      body { font: 15px/1.5 -apple-system, sans-serif; margin: 24px; color: #1d1d1f; max-width: 46em; }
      h1 { font-size: 22px; } h2 { font-size: 15px; margin-top: 28px; color: #6e6e73; }
      a { color: #0066cc; } li { margin: 4px 0; }
    </style></head><body>
    \(body)
    </body></html>
    """
}

// One printable line: the only shape page text may take on the wire (mac/UI-PROTOCOL.md).
func wireLine(_ s: String, cap: Int = 1500) -> String {
    let flat = s.unicodeScalars.map { $0.value < 0x20 || $0.value == 0x7f ? " " : String($0) }.joined()
    return String(collapseSpaces(flat).prefix(cap))
}

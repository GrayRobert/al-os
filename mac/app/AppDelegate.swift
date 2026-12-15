import Cocoa

// The window: chat on the left, the reader on the right, model picker in the toolbar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let chat = ChatView()
    private let reader = ReaderView()
    private let bridge = EngineBridge()
    private let fetcher = Reader()
    private let statusItem = NSTextField(labelWithString: "")
    private var picker: NSSegmentedControl!
    private var browseOpen = false

    func applicationDidFinishLaunching(_ note: Notification) {
        buildWindow()
        wireUp()
        startEngine()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ note: Notification) { bridge.stop() }

    private func buildWindow() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "AL-OS"
        window.center()

        let chatColumn = NSStackView(views: [chat.scrollView, chat.input])
        chatColumn.orientation = .vertical
        chatColumn.spacing = 6
        chatColumn.edgeInsets = NSEdgeInsets(top: 8, left: 8, bottom: 8, right: 4)
        chat.scrollView.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true

        let readerColumn = NSStackView(views: [reader.urlField, reader.webView])
        readerColumn.orientation = .vertical
        readerColumn.spacing = 4
        readerColumn.edgeInsets = NSEdgeInsets(top: 8, left: 4, bottom: 8, right: 8)

        let split = NSSplitView(frame: window.contentView!.bounds)
        split.isVertical = true
        split.dividerStyle = .thin
        split.addSubview(chatColumn)
        split.addSubview(readerColumn)
        split.autoresizingMask = [.width, .height]
        window.contentView!.addSubview(split)

        statusItem.font = .systemFont(ofSize: 11)
        statusItem.textColor = .tertiaryLabelColor
        statusItem.frame = NSRect(x: 10, y: 2, width: 700, height: 16)
        statusItem.autoresizingMask = [.width]
        window.contentView!.addSubview(statusItem, positioned: .below, relativeTo: split)

        window.toolbar = makeToolbar()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "main")
        picker = NSSegmentedControl(labels: ["Local 7B", "Claude"], trackingMode: .selectOne,
                                    target: self, action: #selector(pickModel(_:)))
        picker.selectedSegment = 0
        picker.setEnabled(false, forSegment: 1)   // the Claude backend lands in a later step
        let item = NSToolbarItem(itemIdentifier: .init("model"))
        item.view = picker
        item.label = "Model"
        toolbar.delegate = ToolbarDelegate.shared
        ToolbarDelegate.shared.items = [item]
        return toolbar
    }

    @objc private func pickModel(_ sender: NSSegmentedControl) {
        if sender.selectedSegment == 1 { sender.selectedSegment = 0 }   // not available yet
    }

    private func wireUp() {
        chat.onSend = { [weak self] text in self?.bridge.sendUser(text) }
        bridge.onFrame = { [weak self] name, body in self?.handleFrame(name, body) }
        bridge.onDisplay = { [weak self] line in
            guard let self = self, !line.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            self.chat.append(line, role: .system)
        }
        bridge.onExit = { [weak self] status in
            self?.chat.append("Alice stopped (status \(status)). Eject the stick before you pull it out.", role: .system)
            self?.chat.setReady(false)
        }
        reader.onHumanNavigate = { [weak self] url in
            // A clicked link is the human naming a host: fetch it through the reader.
            self?.openPage(url: url, browseID: nil)
        }
    }

    private func startEngine() {
        // The app sits on the stick; the engine launcher is next to the bundle.
        let stickRoot = Bundle.main.bundleURL
            .deletingLastPathComponent()   // Alice.app/
        do {
            try bridge.start(stickRoot: stickRoot)
        } catch {
            chat.append("I could not start my engine: \(error.localizedDescription)", role: .system)
            statusItem.stringValue = "engine failed to start"
        }
    }

    private func handleFrame(_ name: String, _ body: String) {
        switch name {
        case "READY":
            chat.setReady(true)
            statusItem.stringValue = "ready"
        case "SAY":
            chat.append(body, role: .system)
        case "STATUS":
            statusItem.stringValue = body
        case "REPLY":
            chat.append(body, role: .alice)
            statusItem.stringValue = ""
        case "BROWSE":
            // body is "<id> <url>"; one browse at a time, chat input held until answered
            let parts = body.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let url = URL(string: String(parts[1])) else {
                bridge.sendBrowseResult(id: String(parts.first ?? "?"), ok: false, text: "bad browse request")
                return
            }
            browseOpen = true
            chat.setReady(false)
            openPage(url: url, browseID: String(parts[0]))
        default:
            chat.append(body, role: .system)
        }
    }

    private func openPage(url: URL, browseID: String?) {
        statusItem.stringValue = "reading \(url.host ?? url.absoluteString)..."
        fetcher.fetch(url) { [weak self] result in
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .success(let page):
                    self.reader.show(page: page)
                    if let id = browseID {
                        let text = ([page.title] + page.paragraphs).joined(separator: " ")
                        self.bridge.sendBrowseResult(id: id, ok: true, text: text)
                    }
                    self.statusItem.stringValue = ""
                case .failure(let error):
                    self.reader.showMessage("I could not read that page: \(error.description)")
                    if let id = browseID {
                        self.bridge.sendBrowseResult(id: id, ok: false, text: error.description)
                    }
                    self.statusItem.stringValue = ""
                }
                if browseID != nil {
                    self.browseOpen = false
                    self.chat.setReady(true)
                }
            }
        }
    }
}

// Minimal fixed toolbar: one item, no customization.
private final class ToolbarDelegate: NSObject, NSToolbarDelegate {
    static let shared = ToolbarDelegate()
    var items: [NSToolbarItem] = []
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        items.first { $0.itemIdentifier == id }
    }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        items.map { $0.itemIdentifier }
    }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        items.map { $0.itemIdentifier }
    }
}

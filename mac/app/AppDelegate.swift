import Cocoa
import WebKit

// The window: chat on the left, the reader on the right, model picker in the toolbar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private let chat = ChatView()
    private lazy var reader = ReaderView()
    private let bridge = EngineBridge()
    private let fetcher = Reader()
    private let statusItem = NSTextField(labelWithString: "")
    private var picker: NSSegmentedControl!
    private var browseOpen = false
    private var didStart = false
    private var quitting = false
    private var quitAttempt = 0
    private var quitSent = false
    private var saveConfirmed = false
#if FIXTURE_READER
    var integrationFixture: (page: Page, output: String)?
    var lifecycleFixture = false
    private var hasFixture: Bool { lifecycleFixture || integrationFixture != nil }
    private var fixtureReady = false
    private var fixtureRendered = false
    private var fixtureReplied = false
    private var fixtureSnapshotStarted = false
    private var fixtureSnapshotSaved = false
    private var launchUptime: TimeInterval = 0
#endif

    func applicationDidFinishLaunching(_ note: Notification) {
        guard !didStart else { return }
        didStart = true
#if FIXTURE_READER
        if !lifecycleFixture { buildWindow() }
#else
        buildWindow()
#endif
        wireUp()
#if FIXTURE_READER
        if let fixture = integrationFixture {
            reader.onFixtureRender = { [weak self] error in
                if let error = error { fputs("fixture render failed: \(error.localizedDescription)\n", stderr); exit(1) }
                fputs("fixture: reader rendered\n", stderr)
                self?.fixtureRendered = true
                self?.captureFixtureWhenReady()
            }
            reader.show(page: fixture.page)
        }
#endif
        startEngine()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard bridge.isRunning else { return .terminateNow }
        if quitting { return .terminateLater }
        quitting = true
        quitAttempt += 1
        let attempt = quitAttempt
        chat.setReady(false)
        statusItem.stringValue = "Saving and stopping..."
        sendQuitIfReady()
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self = self, self.quitting, self.quitAttempt == attempt else { return }
            self.quitting = false
            self.statusItem.stringValue = "Still running. Do not eject the stick."
#if FIXTURE_READER
            if self.hasFixture { exit(1) }
#endif
            sender.reply(toApplicationShouldTerminate: false)
        }
        return .terminateLater
    }

    private func sendQuitIfReady() {
        guard quitting, !browseOpen, !quitSent else { return }
        quitSent = true
        bridge.sendUser("!kill")
    }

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

        var splitFrame = window.contentView!.bounds
        splitFrame.origin.y += 24
        splitFrame.size.height -= 24
        let split = NSSplitView(frame: splitFrame)
        split.isVertical = true
        split.dividerStyle = .thin
        split.addSubview(chatColumn)
        split.addSubview(readerColumn)
        split.autoresizingMask = [.width, .height]
        window.contentView!.addSubview(split)

        statusItem.font = .systemFont(ofSize: 11)
        statusItem.textColor = .secondaryLabelColor
        statusItem.frame = NSRect(x: 10, y: 4, width: 700, height: 16)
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
            if self.quitting && line == "  [alice*] I saved my skills to the stick." {
                self.saveConfirmed = true
#if FIXTURE_READER
                if self.hasFixture { fputs("fixture: got engine save acknowledgement\n", stderr) }
#endif
            }
            self.chat.append(line, role: .system)
        }
        bridge.onExit = { [weak self] status in
            let message = status == 0 ? "Alice stopped. Eject the stick before you pull it out." :
                "Alice stopped with status \(status). I could not verify a clean save."
            self?.chat.append(message, role: .system)
            self?.chat.setReady(false)
            guard let self = self else { return }
#if FIXTURE_READER
            if self.hasFixture {
                guard self.quitting, self.quitSent, self.fixtureReplied, status == 0, self.saveConfirmed,
                      self.lifecycleFixture || self.fixtureSnapshotSaved else {
                    fputs("fixture stopped before confirmed save, reap and EOF (engine status \(status))\n", stderr)
                    exit(1)
                }
                print("fixture confirmed save, launcher reap and stdout EOF")
                fflush(stdout)
            }
#endif
            if self.quitting {
                self.quitting = false
                NSApp.reply(toApplicationShouldTerminate: status == 0 && self.saveConfirmed)
            }
        }

    }

    private func startEngine() {
        // Window staging layout: ALOSDATA/mac/Alice.app. Never search other volumes for a launcher.
        let mac = Bundle.main.bundleURL.deletingLastPathComponent()
        guard mac.lastPathComponent == "mac" else {
#if FIXTURE_READER
            if hasFixture { fputs("fixture launch failed: app is not in the staged mac folder\n", stderr); exit(1) }
#endif
            statusItem.stringValue = "Open Alice.app from the stick's mac folder."
            return
        }
        let stickRoot = mac.deletingLastPathComponent()
#if FIXTURE_READER
        bridge.traceFixture = hasFixture
        launchUptime = ProcessInfo.processInfo.systemUptime
#endif
        do {
            try bridge.start(stickRoot: stickRoot)
#if FIXTURE_READER
            if hasFixture {
                let readyLimit = TimeInterval(ProcessInfo.processInfo.environment["AL_FIXTURE_READY_TIMEOUT"] ?? "") ?? 240
                DispatchQueue.main.asyncAfter(deadline: .now() + readyLimit) { [weak self] in
                    guard let self = self, !self.fixtureReady else { return }
                    let lock = stickRoot.appendingPathComponent("ALOS-window-session.lock").path
                    let held = FileManager.default.fileExists(atPath: lock)
                    fputs("fixture startup stopped: no READY in \(Int(readyLimit))s (launcher pending: \(self.bridge.isRunning), lock present: \(held))\n", stderr)
                    exit(1)
                }
            }
#endif
        } catch {
#if FIXTURE_READER
            if hasFixture { fputs("fixture launch failed: \(error.localizedDescription)\n", stderr); exit(1) }
#endif
            chat.append("I could not start my engine: \(error.localizedDescription)", role: .system)
            statusItem.stringValue = "engine failed to start"
        }
    }

    private func handleFrame(_ name: String, _ body: String) {
        switch name {
        case "READY":
            chat.setReady(true)
            statusItem.stringValue = "Ready"
#if FIXTURE_READER
            if hasFixture {
                fixtureReady = true
                fputs(String(format: "fixture: got engine READY in %.2fs\n",
                             ProcessInfo.processInfo.systemUptime - launchUptime), stderr)
                chat.append("Show me the fixture reader.", role: .user)
                bridge.sendUser("Show me the fixture reader.")
            }
#endif
        case "SAY":
            chat.append(body, role: .system)
        case "STATUS":
            statusItem.stringValue = body
        case "REPLY":
            chat.append(body, role: .alice)
            statusItem.stringValue = "Ready"
#if FIXTURE_READER
            if hasFixture {
                guard body == "Fixture engine reply verified." else { exit(1) }
                fixtureReplied = true
                fputs("fixture: got synthetic engine reply\n", stderr)
                statusItem.stringValue = "Ready | local fixture"
                if lifecycleFixture { NSApp.terminate(nil) }
                else { captureFixtureWhenReady() }
            }
#endif
        case "BROWSE":
#if FIXTURE_READER
            if hasFixture { fputs("unexpected browser request during offline fixture\n", stderr); exit(1) }
#endif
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

#if FIXTURE_READER
    private func captureFixtureWhenReady() {
        guard let fixture = integrationFixture, fixtureRendered, fixtureReplied, !fixtureSnapshotStarted else { return }
        fixtureSnapshotStarted = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self else { exit(1) }
            self.window.displayIfNeeded()
            fputs("fixture: rendering the window in process\n", stderr)
            var finished = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
                guard !finished else { return }
                fputs("fixture window render timed out\n", stderr)
                exit(1)
            }
            self.renderWindow(to: fixture.output) { error in
                finished = true
                if let error = error {
                    fputs("fixture window render failed: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
                guard let bytes = try? Data(contentsOf: URL(fileURLWithPath: fixture.output)),
                      bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else { exit(1) }
                self.fixtureSnapshotSaved = true
                print("full-window fixture screenshot captured")
                fflush(stdout)
                NSApp.terminate(nil)
            }
        }
    }

    // Screen capture needs a Screen Recording grant that a CI runner has nobody to approve, and
    // /usr/sbin/screencapture simply hung there. Draw the window's own view tree instead and paste
    // the reader's WebKit snapshot into its frame, which needs no permission at all.
    private func renderWindow(to path: String, done: @escaping (Error?) -> Void) {
        guard let content = window.contentView else {
            done(NSError(domain: "ALOS", code: 1, userInfo: [NSLocalizedDescriptionKey: "no window content"]))
            return
        }
        let root = content.superview ?? content
        guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else {
            done(NSError(domain: "ALOS", code: 2, userInfo: [NSLocalizedDescriptionKey: "no bitmap for the window"]))
            return
        }
        root.cacheDisplay(in: root.bounds, to: rep)
        let web = reader.webView
        let frame = root.convert(web.convert(web.bounds, to: nil), from: nil)
        web.takeSnapshot(with: WKSnapshotConfiguration()) { image, error in
            if let image = image {
                if let context = NSGraphicsContext(bitmapImageRep: rep) {
                    NSGraphicsContext.saveGraphicsState()
                    NSGraphicsContext.current = context
                    image.draw(in: frame)
                    NSGraphicsContext.restoreGraphicsState()
                }
            } else if error != nil {
                fputs("fixture: the reader snapshot failed, keeping the rest of the window\n", stderr)
            }
            fputs(String(format: "fixture: window image %dx%d, reader at %.0f,%.0f %.0fx%.0f\n",
                         rep.pixelsWide, rep.pixelsHigh, frame.origin.x, frame.origin.y,
                         frame.size.width, frame.size.height), stderr)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                done(NSError(domain: "ALOS", code: 3, userInfo: [NSLocalizedDescriptionKey: "could not encode the window"]))
                return
            }
            do {
                try png.write(to: URL(fileURLWithPath: path), options: .atomic)
                done(nil)
            } catch {
                done(error)
            }
        }
    }
#endif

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
                    if !self.quitting { self.chat.setReady(true) }
                    self.sendQuitIfReady()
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

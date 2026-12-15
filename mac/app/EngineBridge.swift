import Foundation

// Talks to the engine (src/init with AL_UI=1) over the framed line protocol in mac/UI-PROTOCOL.md.
// Frames arrive as AL:NAME:body; anything without the prefix is display text. Chat lines starting
// with "AL:" are never sent.
final class EngineBridge {
    private var process: Process?
    private let toEngine = Pipe()
    private let fromEngine = Pipe()
    private var buffer = Data()
    private var outputClosed = false
    private var exitStatus: Int32?

    var onFrame: (_ name: String, _ body: String) -> Void = { _, _ in }
    var onDisplay: (_ text: String) -> Void = { _ in }
    var onExit: (_ status: Int32) -> Void = { _ in }
#if FIXTURE_READER
    var traceFixture = false
    private var tracedFirstBytes = false
    private func trace(_ message: String) {
        if traceFixture { fputs("fixture bridge: \(message)\n", stderr) }
    }
#endif

    func start(stickRoot: URL) throws {
        let launcher = stickRoot.resolvingSymlinksInPath().appendingPathComponent("alice")
        guard launcher.resolvingSymlinksInPath() == launcher,
              FileManager.default.isExecutableFile(atPath: launcher.path) else {
            throw NSError(domain: "ALOS", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "the Alice launcher is not on this stick at \(launcher.path)"])
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [launcher.path]
        var env = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
#if FIXTURE_READER
        if traceFixture { env["AL_WINDOW_FIXTURE_TRACE"] = "1" }
        for key in ["AL_TEST_RAMGB", "AL_NOWARM", "AL_AUTOSLEEP"] {
            env[key] = ProcessInfo.processInfo.environment[key]
        }
#endif
        env["AL_UI"] = "1"
        process.environment = env
        process.standardInput = toEngine
        process.standardOutput = fromEngine
#if FIXTURE_READER
        process.standardError = traceFixture ? FileHandle.standardError : FileHandle.nullDevice
#else
        process.standardError = FileHandle.nullDevice
#endif
        process.terminationHandler = { [weak self] p in
            DispatchQueue.main.async {
#if FIXTURE_READER
                self?.trace("launcher exited with status \(p.terminationStatus)")
#endif
                self?.exitStatus = p.terminationStatus
                self?.finishIfDrained()
            }
        }
        fromEngine.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async {
#if FIXTURE_READER
                    self?.trace("stdout EOF")
#endif
                    self?.outputClosed = true
                    self?.finishIfDrained()
                }
                return
            }
#if FIXTURE_READER
            if let self = self, self.traceFixture, !self.tracedFirstBytes {
                self.tracedFirstBytes = true
                self.trace("first stdout chunk (\(data.count) bytes received)")
            }
#endif
            self?.ingest(data)
        }
        try process.run()
        self.process = process
#if FIXTURE_READER
        trace("started launcher (pid \(process.processIdentifier))")
#endif
    }

    private func ingest(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0a) {
            let line = buffer.prefix(upTo: newline)
            buffer.removeSubrange(...newline)
            var text = String(decoding: line, as: UTF8.self)
            if text.hasSuffix("\r") { text.removeLast() }
            DispatchQueue.main.async { self.route(text) }
        }
    }

    private func route(_ line: String) {
        guard line.hasPrefix("AL:") else { onDisplay(line); return }
        let rest = line.dropFirst(3)
        guard let colon = rest.firstIndex(of: ":") else { onDisplay(line); return }
        let name = String(rest[..<colon])
        let body = String(rest[rest.index(after: colon)...])
        onFrame(name, body)
    }

    func sendUser(_ text: String) {
        // Never forward a chat line that looks like a control frame (the engine drops them too).
        guard !text.hasPrefix("AL:") else {
            onDisplay("  [window] lines that start with AL: are not sent.")
            return
        }
        write(text)
    }

    func sendBrowseResult(id: String, ok: Bool, text: String) {
        write("AL:BROWSE-RESULT:\(id):\(ok ? "OK" : "ERR"):\(wireLine(text, cap: ok ? 1500 : 300))")
    }

    private func write(_ line: String) {
        let cleaned = line.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        guard isRunning, let bytes = (cleaned + "\n").data(using: .utf8) else { return }
        do { try toEngine.fileHandleForWriting.write(contentsOf: bytes) } catch {
            onDisplay("Could not deliver input to the engine.")
        }
    }

    private func finishIfDrained() {
        guard outputClosed, let status = exitStatus else { return }
        exitStatus = nil
        process = nil
        onExit(status)
    }

    var isRunning: Bool { process != nil }
}

import Cocoa
import WebKit

// Entry point. Modes:
//   (no args)            the window
//   --selftest           stick-layout sanity, no window; exits 0 or 1
//   --snapshot OUT.png FIXTURE.html   render local fixture bytes, with no HTTP (fixture build only).

if CommandLine.arguments.contains("--selftest") {
    // Keep this dependency-free: it also runs on the CI runner before any stick exists.
    let mac = Bundle.main.bundleURL.deletingLastPathComponent()
    let root = mac.deletingLastPathComponent()
    let launcher = root.appendingPathComponent("alice").path
#if FIXTURE_READER
    if ProcessInfo.processInfo.environment["AL_TEST_FIXTURES"] == "1" {
        print("AliceUI selftest ok (build check only)")
        exit(0)
    }
#endif
    guard mac.lastPathComponent == "mac", FileManager.default.isExecutableFile(atPath: launcher) else {
        print("AliceUI selftest FAILED: no executable engine launcher next to the bundle at \(launcher)")
        exit(1)
    }
    print("AliceUI selftest ok")
    exit(0)
}

if let flag = CommandLine.arguments.firstIndex(of: "--snapshot") {
#if FIXTURE_READER
    guard CommandLine.arguments.count == flag + 3 else {
        print("usage: --snapshot OUT.png FIXTURE.html"); exit(2)
    }
    let out = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
    let fixture = URL(fileURLWithPath: CommandLine.arguments[flag + 2])
    guard let html = try? String(contentsOf: fixture, encoding: .utf8) else {
        print("could not read the local UTF-8 fixture"); exit(1)
    }
    // Metadata only. ReaderView still constructs its own document with no remote base URL.
    let fixtureSource = URL(string: "https://fixture-one.test/plain")!
    let page = extractHTML(html, finalURL: fixtureSource)
    guard !page.paragraphs.isEmpty else { print("fixture contained no readable text"); exit(1) }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let readerView = ReaderView()
    let frame = NSRect(x: 0, y: 0, width: 900, height: 700)
    let host = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
    host.contentView = readerView.webView
    host.orderFrontRegardless()
    readerView.onFixtureRender = { error in
        if let error = error {
            print("fixture render failed: \(error.localizedDescription)"); exit(1)
        }
        let config = WKSnapshotConfiguration()
        config.rect = readerView.webView.bounds
        readerView.webView.takeSnapshot(with: config) { image, error in
            guard let image = image,
                  let tiff = image.tiffRepresentation,
                  let rep = NSBitmapImageRep(data: tiff),
                  let png = rep.representation(using: .png, properties: [:]), !png.isEmpty else {
                print("snapshot failed: \(error?.localizedDescription ?? "no image")"); exit(1)
            }
            do {
                try png.write(to: out, options: .atomic)
                print("snapshot written: \(out.path)")
                exit(0)
            } catch {
                print("snapshot write failed: \(error.localizedDescription)"); exit(1)
            }
        }
    }
    readerView.show(page: page)
    DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
        print("fixture render/snapshot timed out: \(readerView.rulesError ?? "no completion")")
        exit(1)
    }
    withExtendedLifetime(host) { app.run() }
    exit(1)
#else
    print("snapshot is only available in the fixture build")
    exit(2)
#endif
}

let app = NSApplication.shared
let delegate = AppDelegate()
let lifecycleRequested = CommandLine.arguments.contains("--window-lifecycle-fixture")
if lifecycleRequested {
#if FIXTURE_READER
    guard CommandLine.arguments.count == 2 else { exit(2) }
    delegate.lifecycleFixture = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 75) {
        fputs("window lifecycle fixture timed out\n", stderr); exit(1)
    }
#else
    print("window lifecycle test is only available in the fixture build")
    exit(2)
#endif
}
if let flag = CommandLine.arguments.firstIndex(of: "--window-fixture") {
#if FIXTURE_READER
    guard CommandLine.arguments.count == flag + 3,
          let html = try? String(contentsOfFile: CommandLine.arguments[flag + 2], encoding: .utf8) else { exit(2) }
    let page = extractHTML(html, finalURL: URL(string: "https://fixture-one.test/plain")!)
    guard !page.paragraphs.isEmpty else { exit(2) }
    delegate.integrationFixture = (page, CommandLine.arguments[flag + 1])
    DispatchQueue.main.asyncAfter(deadline: .now() + 75) {
        fputs("full-window fixture timed out\n", stderr); exit(1)
    }
#else
    print("full-window test is only available in the fixture build")
    exit(2)
#endif
}
app.delegate = delegate
app.setActivationPolicy(lifecycleRequested ? .accessory : .regular)
if lifecycleRequested {
    // Explicitly finish startup for an accessory app with no windows or Finder activation.
    fputs("fixture: starting accessory app lifecycle\n", stderr)
    app.finishLaunching()
} else {
    app.activate(ignoringOtherApps: true)
}
app.run()

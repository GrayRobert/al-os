import Cocoa
import WebKit

// Entry point. Modes:
//   (no args)            the window
//   --selftest           stick-layout sanity, no window; exits 0 or 1
//   --snapshot OUT.png URL   render one page through the reader and save a PNG (CI visual evidence).
//                      AL_TEST_FIXTURES=1 lets the snapshot and selftest read plain-http fixture hosts.

func fixtureConfig() -> ReaderConfig {
    if ProcessInfo.processInfo.environment["AL_TEST_FIXTURES"] == "1" {
        let hosts = (ProcessInfo.processInfo.environment["AL_TEST_FIXTURE_HOSTS"] ?? "")
            .split(separator: ",").map(String.init)
        return ReaderConfig(allowPlainHTTP: true, allowedHosts: hosts)
    }
    return .default
}

if CommandLine.arguments.contains("--selftest") {
    // Keep this dependency-free: it also runs on the CI runner before any stick exists.
    let root = Bundle.main.bundleURL.deletingLastPathComponent()
    let launcher = root.appendingPathComponent("alice").path
    if ProcessInfo.processInfo.environment["AL_TEST_FIXTURES"] == "1" {
        print("AliceUI selftest ok (build check only)")
        exit(0)
    }
    guard FileManager.default.isExecutableFile(atPath: launcher) else {
        print("AliceUI selftest FAILED: no executable engine launcher next to the bundle at \(launcher)")
        exit(1)
    }
    print("AliceUI selftest ok")
    exit(0)
}

if let flag = CommandLine.arguments.firstIndex(of: "--snapshot"),
   CommandLine.arguments.count > flag + 2 {
    let out = CommandLine.arguments[flag + 1]
    let urlString = CommandLine.arguments[flag + 2]
    guard let url = URL(string: urlString) else { print("bad URL"); exit(1) }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let readerView = ReaderView()
    readerView.webView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
    Reader().fetch(url, config: fixtureConfig()) { result in
        DispatchQueue.main.async {
            switch result {
            case .success(let page):
                readerView.show(page: page)
            case .failure(let error):
                readerView.showMessage(error.description)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                let config = WKSnapshotConfiguration()
                config.rect = readerView.webView.bounds
                readerView.webView.takeSnapshot(with: config) { image, error in
                    guard let image = image,
                          let tiff = image.tiffRepresentation,
                          let rep = NSBitmapImageRep(data: tiff),
                          let png = rep.representation(using: .png, properties: [:]) else {
                        print("snapshot failed: \(error?.localizedDescription ?? "no image")"); exit(1)
                    }
                    do {
                        try png.write(to: URL(fileURLWithPath: out))
                        print("snapshot written: \(out)")
                        exit(0)
                    } catch {
                        print("snapshot write failed: \(error.localizedDescription)"); exit(1)
                    }
                }
            }
        }
    }
    app.run()
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.activate(ignoringOtherApps: true)
app.run()

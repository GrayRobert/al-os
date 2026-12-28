import Foundation

// Exercises the production bridge implementation and actual staged launcher, without Cocoa.
// Only a fixed synthetic prompt and a local stand-in generator are used.
func note(_ text: String) { fputs("bridge fixture: \(text)\n", stderr) }
func fail(_ text: String) -> Never { note(text); exit(1) }
guard CommandLine.arguments.count == 2 else { exit(2) }
let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let lock = root.appendingPathComponent("ALOS-window-session.lock").path
let bridge = EngineBridge()
bridge.traceFixture = true
var phase = "READY"
let started = ProcessInfo.processInfo.systemUptime
var phaseStart = started
let readyLimit = TimeInterval(ProcessInfo.processInfo.environment["AL_FIXTURE_READY_TIMEOUT"] ?? "") ?? 240
var save = false
var finished = false
var startupMessages = 0

func enter(_ next: String) {
    phase = next
    phaseStart = ProcessInfo.processInfo.systemUptime
    note("waiting for \(phase)")
}

bridge.onFrame = { name, text in
    switch name {
    case "READY":
        guard phase == "READY", FileManager.default.fileExists(atPath: lock) else { fail("unexpected READY or missing session lock") }
        note(String(format: "READY in %.2fs", ProcessInfo.processInfo.systemUptime - started))
        enter("synthetic reply")
        bridge.sendUser("Show me the fixture reader.")
    case "REPLY":
        guard phase == "synthetic reply", text == "Fixture engine reply verified." else { fail("unexpected synthetic reply") }
        enter("save, reap and EOF")
        bridge.sendUser("!kill")
    case "BROWSE": fail("offline fixture requested a browser")
    case "SAY":
        if phase == "READY", startupMessages < 12 {
            startupMessages += 1
            note("startup SAY: \(text.prefix(220))")
        }
    default: break
    }
}
bridge.onDisplay = { line in
    if phase == "READY", !line.isEmpty, startupMessages < 12 {
        startupMessages += 1
        note("startup text: \(line.prefix(220))")
    }
    if phase == "save, reap and EOF", line == "  [alice*] I saved my skills to the stick." {
        save = true
        note("engine acknowledged save")
    }
}
bridge.onExit = { status in
    guard phase == "save, reap and EOF", save, status == 0, !bridge.isRunning,
          !FileManager.default.fileExists(atPath: lock) else {
        fail("launcher or save unconfirmed after reap/EOF (phase \(phase), exit \(status), save \(save))")
    }
    finished = true
    print("fixture confirmed save, launcher reap and stdout EOF")
}

note("starting Foundation-only engine bridge")
do { try bridge.start(stickRoot: root) }
catch { fail("failed to start staged launcher: \(error.localizedDescription)") }
while !finished {
    let limit: TimeInterval = phase == "save, reap and EOF" ? 28 : readyLimit
    if ProcessInfo.processInfo.systemUptime - phaseStart > limit {
        fail("deadline for \(phase) (pending \(bridge.isRunning), lock present \(FileManager.default.fileExists(atPath: lock)))")
    }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
}

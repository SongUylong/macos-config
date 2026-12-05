// move-to-space N — move the focused window to desktop N on macOS 27.
//
// yabai's `window --space` needs its scripting addition, which can't load on macOS 27,
// so this uses the built-in trick instead: hold the window by its title bar, press
// macOS's own "Switch to Desktop N" shortcut (ctrl-N, see config/notchdock/hotkeys.sh),
// then let go. The window travels with the pointer to the new desktop.
//
// Build: swiftc -O move-to-space.swift -o ~/.local/bin/move-to-space
import AppKit
import CoreGraphics
import Foundation

struct Win: Decodable { let id: Int; let space: Int; let display: Int; let frame: F
    struct F: Decodable { let x, y, w, h: Double } }
struct Space: Decodable { let index: Int; let display: Int }

func yabai(_ args: String...) -> Data {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/local/bin/yabai")
    p.arguments = ["-m"] + args
    let out = Pipe(); p.standardOutput = out; p.standardError = Pipe()
    try? p.run(); p.waitUntilExit()
    return out.fileHandleForReading.readDataToEndOfFile()
}

guard CommandLine.arguments.count == 2, let target = Int(CommandLine.arguments[1]), (1...9).contains(target) else {
    FileHandle.standardError.write("usage: move-to-space <1-9>\n".data(using: .utf8)!); exit(2)
}
// One line per run in /tmp/move-to-space.log, to see why a shortcut press did nothing.
func log(_ msg: String) {
    let line = "\(Date()) target=\(target) \(msg)\n"
    if let h = FileHandle(forWritingAtPath: "/tmp/move-to-space.log") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
    else { FileManager.default.createFile(atPath: "/tmp/move-to-space.log", contents: line.data(using: .utf8)) }
}
guard let win = try? JSONDecoder().decode(Win.self, from: yabai("query", "--windows", "--window")) else { log("no focused window"); exit(1) }
guard win.space != target else { log("already on that desktop"); exit(0) }
let spaces = (try? JSONDecoder().decode([Space].self, from: yabai("query", "--spaces"))) ?? []
guard let dest = spaces.first(where: { $0.index == target }) else { log("desktop \(target) does not exist (have \(spaces.count))"); exit(1) }

let digitKeys: [CGKeyCode] = [18, 19, 20, 21, 23, 22, 26, 28, 25]   // 1..9
let src = CGEventSource(stateID: .hidSystemState)
func mouse(_ type: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}
func key(_ code: CGKeyCode, _ flags: CGEventFlags) {
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down); e?.flags = flags
        e?.post(tap: .cghidEventTap)
    }
}
let ms: (Int) -> Void = { usleep(useconds_t($0 * 1000)) }

// Wait (up to 1.5 s) until the alt/shift of the skhd shortcut are physically released,
// or they'd mix into the drag and the ctrl-N.
let startFlags = CGEventSource.flagsState(.hidSystemState)
for _ in 0..<75 {
    let f = CGEventSource.flagsState(.hidSystemState)
    if f.intersection([.maskAlternate, .maskShift, .maskCommand, .maskControl]).isEmpty { break }
    ms(20)
}

let restore = CGEvent(source: nil)?.location ?? .zero
// Title bar grab point: right of the traffic lights, in the top strip that Chromium
// and Electron apps also leave draggable above their tabs.
let grab = CGPoint(x: win.frame.x + min(90, win.frame.w / 3), y: win.frame.y + 6)

mouse(.mouseMoved, grab); ms(20)
mouse(.leftMouseDown, grab); ms(25)
var held = CGPoint(x: grab.x + 4, y: grab.y)
mouse(.leftMouseDragged, held); ms(30)                  // "pick up" the window

if dest.display != win.display,
   let d = try? JSONSerialization.jsonObject(with: yabai("query", "--displays", "--display", String(dest.display))) as? [String: Any],
   let f = d["frame"] as? [String: Double], let dx = f["x"], let dy = f["y"], let dw = f["w"] {
    // Carry the window over to the other monitor before switching its desktop.
    let to = CGPoint(x: dx + dw / 2, y: dy + 40)
    for i in 1...8 {
        let t = Double(i) / 8
        held = CGPoint(x: held.x + (to.x - held.x) * t, y: held.y + (to.y - held.y) * t)
        mouse(.leftMouseDragged, held); ms(8)
    }
    ms(40)
}

key(digitKeys[target - 1], .maskControl); ms(Int(ProcessInfo.processInfo.environment["MTS_HOLD_MS"] ?? "300")!)       // switch desktop while holding
mouse(.leftMouseDragged, CGPoint(x: held.x + 1, y: held.y)); ms(20)
mouse(.leftMouseUp, CGPoint(x: held.x + 1, y: held.y)); ms(20)
mouse(.mouseMoved, restore)
log("window \(win.id) from space \(win.space) flags-at-start=\(startFlags.rawValue)")

// Floating dictation pill (bottom-center) in the Lumen Pixel style.
//   dictate-hud <out.wav>
//   records 16 kHz mono WAV and draws a live waveform.
//   SIGUSR1 -> stop recording, show "transcribing" dots, touch <out.wav>.done
//   SIGTERM -> fade out and quit
// Build: swiftc -O dictate-hud.swift -o dictate-hud
import AppKit
import AVFoundation

let outURL = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/tmp/dictate.wav")

// Lumen dictation pill (ported from lumen/dictation/lumen-dictate.py): pixel box with an ink
// outline, violet border (gold while transcribing), status icon, Silkscreen title, 56-bar
// waveform in violet / lavender / gold, a game-style timer and the hotkey hint.
func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: a)
}
enum L {
    static let ink = hex(0x0d0821), panel = hex(0x21183f), panelLight = hex(0x2d2257)
    static let lavender = hex(0xb9a6ff), violet = hex(0x6b4fd8), gold = hex(0xffc857), goldShine = hex(0xfff1b8)
    static let red = hex(0xff5d73), dim = hex(0x8f80c8)
    static func hud(_ size: CGFloat) -> NSFont { NSFont(name: "Silkscreen", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .bold) }
}
let W: CGFloat = 600, H: CGFloat = 132, PW: CGFloat = 560, PH: CGFloat = 92, BARS = 56

final class PillView: NSView {
    var levels = [CGFloat](repeating: 0, count: BARS)
    var transcribing = false
    var phase: CGFloat = 0          // seconds since start
    var seconds = 0
    override var isFlipped: Bool { true }   // same coordinates as the Qt original

    private func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor) {
        c.setFill(); NSRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded()).fill()
    }
    private func text(_ s: String, _ font: NSFont, _ c: NSColor, _ r: NSRect, right: Bool = false) {
        let ps = NSMutableParagraphStyle(); ps.alignment = right ? .right : .left
        let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c, .paragraphStyle: ps]
        let h = (s as NSString).size(withAttributes: a).height
        (s as NSString).draw(in: NSRect(x: r.minX, y: r.midY - h / 2, width: r.width, height: h), withAttributes: a)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.shouldAntialias = false
        let x0 = (W - PW) / 2, y0 = (H - PH) / 2
        let accent = transcribing ? L.gold : L.red
        // pixel box: offset shadow, ink outline, accent border, panel fill, shine strip
        fill(x0 + 5, y0 + 5, PW, PH, hex(0x0d0821, 0.7))
        fill(x0 - 2, y0 - 2, PW + 4, PH + 4, L.ink)
        fill(x0, y0, PW, PH, transcribing ? accent : L.violet)
        fill(x0 + 3, y0 + 3, PW - 6, PH - 6, L.panel)
        fill(x0 + 3, y0 + 3, PW - 6, 3, L.panelLight)

        // status icon: pulsing red block while recording, pixel spinner while transcribing
        let cx = x0 + 34, cy = y0 + 46
        if transcribing {
            for i in 0..<8 {
                let a = CGFloat(i) / 8 * 2 * .pi
                let lit = ((Int(phase * 14) - i) % 8 + 8) % 8
                fill(cx + cos(a) * 11 - 3, cy + sin(a) * 11 - 3, 6, 6, L.gold.withAlphaComponent(max(0.15, 1 - CGFloat(lit) / 6)))
            }
        } else {
            let pulse = 0.5 + 0.5 * sin(phase * 6), s = 10 + 4 * pulse
            fill(cx - s / 2 - 2, cy - s / 2 - 2, s + 4, s + 4, L.ink)
            fill(cx - s / 2, cy - s / 2, s, s, L.red.withAlphaComponent(0.65 + 0.35 * pulse))
        }
        NSGraphicsContext.current?.shouldAntialias = true
        text(transcribing ? "TRANSCRIBING" : "LISTENING", L.hud(13), transcribing ? accent : L.lavender,
             NSRect(x: x0 + 66, y: y0 + 12, width: 300, height: 18))
        NSGraphicsContext.current?.shouldAntialias = false

        // waveform
        let body = NSRect(x: x0 + 66, y: y0 + 34, width: PW - 66 - 120, height: 44)
        let bw: CGFloat = 5, gap: CGFloat = 2
        let n = min(BARS, Int((body.width + gap) / (bw + gap)))
        for (i, lv) in levels.suffix(n).enumerated() {
            let x = body.minX + CGFloat(i) * (bw + gap)
            var h: CGFloat, c: NSColor
            if transcribing {   // frozen waveform with a gold scan sweeping across it
                let d = abs(CGFloat(i) - (phase * 40).truncatingRemainder(dividingBy: CGFloat(n + 12)) + 6)
                let glow = max(0, 1 - d / 6)
                h = max(4, lv * body.height * 0.6 + glow * 10)
                c = glow > 0.3 ? L.gold : L.violet
            } else {
                h = max(4, lv * body.height)
                c = lv > 0.72 ? L.gold : lv > 0.3 ? L.lavender : L.violet
                if i >= n - 1 { c = L.goldShine }
            }
            h = CGFloat(Int(h) / 2 * 2)
            fill(x, body.midY - h / 2, bw, h, c)
        }

        // right side: timer and hotkey hint
        NSGraphicsContext.current?.shouldAntialias = true
        text(String(format: "%d:%02d", seconds / 60, seconds % 60), L.hud(22), transcribing ? L.dim : L.gold,
             NSRect(x: x0 + PW - 118, y: y0 + 18, width: 96, height: 30), right: true)
        if !transcribing {
            text("CTRL+SPACE", L.hud(13), L.dim, NSRect(x: x0 + PW - 150, y: y0 + 52, width: 128, height: 18), right: true)
        }
    }
}

final class App: NSObject, NSApplicationDelegate {
    var panel: NSPanel!
    let view = PillView(frame: NSRect(x: 0, y: 0, width: W, height: H))
    let started = Date()
    var recorder: AVAudioRecorder?
    var timer: Timer?
    var sources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        // Bottom centre of the screen under the pointer, like Lumen.
        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
        let f = screen.visibleFrame
        panel = NSPanel(contentRect: NSRect(x: f.midX - W / 2, y: f.minY + 24, width: W, height: H),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .statusBar; panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
        // slide up from below and fade in
        let end = panel.frame
        panel.setFrame(end.offsetBy(dx: 0, dy: -60), display: false)
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup {
            $0.duration = 0.26; $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1)
            panel.animator().alphaValue = 1; panel.animator().setFrame(end, display: true)
        }

        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
                                       AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
                                       AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false]
        recorder = try? AVAudioRecorder(url: outURL, settings: settings)
        recorder?.isMeteringEnabled = true
        recorder?.record()

        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
        trap(SIGUSR1) { [weak self] in self?.stop() }
        trap(SIGTERM) { [weak self] in self?.quit() }
        trap(SIGINT) { [weak self] in self?.stop() }
    }

    func trap(_ sig: Int32, _ h: @escaping () -> Void) {
        signal(sig, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        s.setEventHandler(handler: h); s.resume(); sources.append(s)
    }

    func tick() {
        view.phase += 1.0 / 30
        if let rec = recorder, rec.isRecording {
            rec.updateMeters()
            let db = CGFloat(rec.averagePower(forChannel: 0))          // -160...0
            let lvl = max(0.05, min(1, pow(10, db / 20) * 4))
            view.levels.removeFirst()
            view.levels.append(lvl * CGFloat.random(in: 0.7...1.0))
            view.seconds = Int(Date().timeIntervalSince(started))
        }
        view.needsDisplay = true
    }

    func stop() {
        guard let rec = recorder, rec.isRecording else { return }
        rec.stop()
        FileManager.default.createFile(atPath: outURL.path + ".done", contents: nil)
        view.transcribing = true
    }

    func quit() {
        stop()
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 },
                                             completionHandler: { NSApp.terminate(nil) })
    }
}

if CommandLine.arguments.count > 2, CommandLine.arguments[1] == "--preview" {
    // dictate-hud --preview out.png [busy]: draw one frame to a PNG (no recording).
    let v = PillView(frame: NSRect(x: 0, y: 0, width: W, height: H))
    v.levels = (0..<BARS).map { 0.15 + 0.8 * abs(sin(CGFloat($0) * 0.45)) * CGFloat(($0 * 7919) % 10) / 10 }
    v.seconds = 7; v.phase = 0.4; v.transcribing = CommandLine.arguments.count > 3
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()

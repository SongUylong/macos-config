// Meeting recorder pill (Lumen). Started by meeting.sh:  meeting-hud <folder>
//
// Records two tracks into <folder>: mic.m4a (your microphone) and sys.m4a (what the Mac plays:
// the other people in a Zoom/Meet call), and shows a small pill at the top right with the
// running time and a live waveform.
//   click the pill / SIGUSR1  -> stop recording, print "STOPPED", keep showing progress
//   right-click               -> stop and print "DISCARD" (nothing is summarised)
//   SIGUSR2                   -> re-read <folder>/stage and show it ("TRANSCRIBING", "SENT", ...)
//   SIGTERM                   -> close
//   meeting-hud --preview out.png [busy]   render one frame to a PNG (no recording)
import AppKit
import AVFoundation
import ScreenCaptureKit

func hex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: a)
}
enum L {
    static let ink = hex(0x0d0821), panel = hex(0x21183f), panelLight = hex(0x2d2257), off = hex(0x3a2f66)
    static let lavender = hex(0xb9a6ff), gold = hex(0xffc857), goldShine = hex(0xfff1b8), red = hex(0xff5d73)
    static let green = hex(0x7cf29a), text = hex(0xf4efff), dim = hex(0xcbbfff), violet = hex(0x6b4fd8)
    static func hud(_ s: CGFloat) -> NSFont { NSFont(name: "Silkscreen", size: s) ?? .monospacedSystemFont(ofSize: s, weight: .bold) }
}

/// What the Mac is playing (the far side of a call), through ScreenCaptureKit's audio tap.
final class SystemAudio: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private var file: AVAudioFile?
    private let url: URL
    private let queue = DispatchQueue(label: "meeting.sysaudio")
    private(set) var level: Float = 0
    private(set) var failed = false
    init(url: URL) { self.url = url }

    func start() {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let display = content.displays.first else { failed = true; return }
                let cfg = SCStreamConfiguration()
                cfg.capturesAudio = true
                cfg.excludesCurrentProcessAudio = true
                cfg.sampleRate = 16000
                cfg.channelCount = 1
                cfg.width = 2; cfg.height = 2                               // we only want the sound
                cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
                let s = SCStream(filter: SCContentFilter(display: display, excludingApplications: [], exceptingWindows: []),
                                 configuration: cfg, delegate: self)
                try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                try await s.startCapture()
                stream = s
            } catch {
                failed = true
                FileHandle.standardError.write("meeting-hud: system audio unavailable: \(error.localizedDescription)\n".data(using: .utf8)!)
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sb.isValid, let fd = sb.formatDescription else { return }
        let format = AVAudioFormat(cmAudioFormatDescription: fd)
        try? sb.withAudioBufferList { abl, _ in
            guard let buf = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: abl.unsafePointer) else { return }
            if file == nil {
                let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                               AVNumberOfChannelsKey: Int(format.channelCount), AVEncoderBitRateKey: 48000]
                file = try? AVAudioFile(forWriting: url, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            }
            try? file?.write(from: buf)
            if let ch = buf.floatChannelData, buf.frameLength > 0 {
                var peak: Float = 0
                let n = Int(buf.frameLength)
                var i = 0
                while i < n { peak = max(peak, abs(ch[0][i])); i += 16 }
                level = peak
            }
        }
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) { failed = true }

    func stop(_ done: @escaping () -> Void) {
        guard let s = stream else { queue.sync { file = nil }; done(); return }
        s.stopCapture { [weak self] _ in
            self?.queue.sync { self?.file = nil }       // closing the file finishes the .m4a
            DispatchQueue.main.async(execute: done)
        }
        stream = nil
    }
}

final class PillView: NSView {
    var seconds = 0
    var levels = [CGFloat](repeating: 0, count: 18)
    var stage: String?            // nil = recording
    var spin = 0
    var hover = false
    var onStop: () -> Void = {}
    var onDiscard: () -> Void = {}
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if stage == nil { onStop() } }
    override func rightMouseDown(with event: NSEvent) { if stage == nil { onDiscard() } }
    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    private func fill(_ r: NSRect, _ c: NSColor) { c.setFill(); r.fill() }
    private func text(_ s: String, _ font: NSFont, _ c: NSColor, x: CGFloat, y: CGFloat) -> CGFloat {
        let a = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: c])
        a.draw(at: NSPoint(x: x, y: y))
        return a.size().width
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.shouldAntialias = false
        let b = bounds, u: CGFloat = 2
        // pixel frame: ink outline with notched corners, gold border, panel fill
        fill(NSRect(x: u, y: 0, width: b.width - 2 * u, height: b.height), L.ink)
        fill(NSRect(x: 0, y: u, width: b.width, height: b.height - 2 * u), L.ink)
        let border = stage == nil ? (hover ? L.goldShine : L.gold) : L.lavender
        fill(b.insetBy(dx: u, dy: u), border)
        fill(b.insetBy(dx: 2 * u, dy: 2 * u), L.panel)
        fill(NSRect(x: 2 * u, y: 2 * u, width: b.width - 4 * u, height: u), L.panelLight)

        let midY = b.height / 2
        if let stage {
            // progress: pixel spinner + stage name
            let frames: [(CGFloat, CGFloat)] = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]
            for (i, f) in frames.enumerated() {
                let on = (i - spin + 8) % 8 < 3
                fill(NSRect(x: 22 + f.0 * 5 - 2, y: midY + f.1 * 5 - 2, width: 4, height: 4), on ? L.gold : L.off)
            }
            let done = stage.hasPrefix("SENT") || stage.hasPrefix("SAVED")
            let bad = stage.hasPrefix("FAILED") || stage.hasPrefix("NO ")
            _ = text(stage, L.hud(12), done ? L.green : bad ? L.red : L.text, x: 40, y: midY - 9)
            return
        }
        // recording: red light, REC, time, waveform, stop button
        fill(NSRect(x: 14, y: midY - 5, width: 10, height: 10), seconds % 2 == 0 ? L.red : hex(0xff5d73, 0.45))
        var x: CGFloat = 32
        x += text("REC", L.hud(12), L.red, x: x, y: midY - 9) + 10
        let t = seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
                                : String(format: "%02d:%02d", seconds / 60, seconds % 60)
        x += text(t, L.hud(15), L.goldShine, x: x, y: midY - 11) + 12
        let stopW: CGFloat = 26
        let barsEnd = b.width - stopW - 18
        let step = (barsEnd - x) / CGFloat(levels.count)
        for (i, v) in levels.enumerated() {
            let h = max(2, (v * 22).rounded())
            fill(NSRect(x: x + CGFloat(i) * step, y: midY - h / 2, width: max(2, step - 2), height: h), v > 0.04 ? L.lavender : L.off)
        }
        let sb = NSRect(x: b.width - stopW - 10, y: midY - 11, width: stopW - 4, height: 22)
        fill(sb, hover ? L.gold : L.panelLight)
        fill(NSRect(x: sb.midX - 4, y: sb.midY - 4, width: 8, height: 8), hover ? L.ink : L.text)
    }
}

final class App: NSObject, NSApplicationDelegate {
    let dir: URL
    var panel: NSPanel!
    let view = PillView(frame: NSRect(x: 0, y: 0, width: 300, height: 44))
    var mic: AVAudioRecorder?
    var sys: SystemAudio?
    var timer: Timer?
    var started = Date()
    var sources: [DispatchSourceSignal] = []
    var stopped = false
    init(dir: URL) { self.dir = dir }

    func applicationDidFinishLaunching(_ n: Notification) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        let f = screen.frame
        panel = NSPanel(contentRect: NSRect(x: f.maxX - 300 - 14, y: f.maxY - 44 - 44, width: 300, height: 44),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = view
        panel.orderFrontRegardless()
        view.onStop = { [weak self] in self?.stop(discard: false) }
        view.onDiscard = { [weak self] in self?.stop(discard: true) }

        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000,
                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000]
        mic = try? AVAudioRecorder(url: dir.appendingPathComponent("mic.m4a"), settings: settings)
        mic?.isMeteringEnabled = true
        mic?.record()
        sys = SystemAudio(url: dir.appendingPathComponent("sys.m4a"))
        sys?.start()

        trap(SIGUSR1) { [weak self] in self?.stop(discard: false) }
        trap(SIGUSR2) { [weak self] in self?.readStage() }
        trap(SIGTERM) { NSApp.terminate(nil) }
        trap(SIGINT) { NSApp.terminate(nil) }
        let t = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.03
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func trap(_ sig: Int32, _ h: @escaping () -> Void) {
        signal(sig, SIG_IGN)
        let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        s.setEventHandler(handler: h); s.resume(); sources.append(s)
    }

    func tick() {
        if view.stage != nil { view.spin = (view.spin + 1) % 8; view.needsDisplay = true; return }
        mic?.updateMeters()
        let db = mic?.averagePower(forChannel: 0) ?? -60
        let m = CGFloat(max(0, min(1, (db + 50) / 45)))
        let s = CGFloat(min(1, (sys?.level ?? 0) * 3))
        view.levels.removeFirst(); view.levels.append(max(m, s))
        view.seconds = Int(Date().timeIntervalSince(started))
        view.needsDisplay = true
    }

    func stop(discard: Bool) {
        guard !stopped else { return }
        stopped = true
        mic?.stop()
        view.stage = discard ? "DISCARDED" : "SAVING AUDIO"
        view.needsDisplay = true
        sys?.stop {
            print(discard ? "DISCARD" : "STOPPED"); fflush(stdout)
            if discard { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { NSApp.terminate(nil) } }
        }
    }

    func readStage() {
        guard let s = try? String(contentsOf: dir.appendingPathComponent("stage"), encoding: .utf8) else { return }
        view.stage = s.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        view.needsDisplay = true
    }
}

let args = CommandLine.arguments
if args.count > 2, args[1] == "--preview" {
    let v = PillView(frame: NSRect(x: 0, y: 0, width: 300, height: 44))
    v.seconds = 754
    v.levels = (0..<18).map { CGFloat(abs(sin(Double($0) * 0.9))) * 0.9 + 0.05 }
    if args.count > 3 { v.stage = "TRANSCRIBING"; v.spin = 2 }
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
    v.cacheDisplay(in: v.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App(dir: URL(fileURLWithPath: args.count > 1 ? args[1] : NSTemporaryDirectory()))
app.delegate = delegate
app.run()

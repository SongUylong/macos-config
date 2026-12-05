import AppKit
import IOKit.ps
import Metal
import QuartzCore
import notify

/// Lumen "Pixel World": the live night-landscape wallpaper of the Fedora Lumen shell
/// (lumen/plasma/pixel-wallpaper), drawn by the same fragment shader translated to Metal
/// (WallpaperShader.swift). One game pixel per fragment into a small drawable (screen / 5),
/// stretched with nearest-neighbour sampling, so the GPU shades very few pixels.
///
/// Battery first: it animates (24 fps, 12 on battery) only while a meaningful part of the desktop
/// shows. Windows covering >= 85% of a screen, a full-screen window, display sleep or the lock
/// screen pause that screen on its last frame. Coverage is re-checked on events (space change,
/// app activate/launch/quit, yabai's window ping), never by polling.
final class WallpaperController {
    static let pixelSize: CGFloat = 5          // screen points per game pixel (QML PixelSize)
    static let frameRate: Double = 24          // QML FrameRate; halved on battery
    static let coveredFraction: CGFloat = 0.85
    private static let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)

    private final class Surface {
        let window: NSWindow
        let layer: CAMetalLayer
        let displayID: CGDirectDisplayID
        var covered = false
        var mostlyCovered = false
        var coverage: CGFloat = 0
        var drawn = false
        init(window: NSWindow, layer: CAMetalLayer, displayID: CGDirectDisplayID) {
            self.window = window; self.layer = layer; self.displayID = displayID
        }
    }

    private let renderer = WallpaperRenderer.shared
    private var surfaces: [Surface] = []
    private var timer: Timer?
    private var timerFPS: Double = 0
    private var asleep = false
    private var locked = false
    private var evalWork: DispatchWorkItem?
    private var yabaiToken: Int32 = NOTIFY_TOKEN_INVALID
    private var powerToken: Int32 = 0
    private var defaultsObserver: NSObjectProtocol?
    private var enabled: Bool { UserDefaults.standard.bool(forKey: "showWallpaper") }
    private var wasEnabled = true

    init(settings: Settings) {
        UserDefaults.standard.register(defaults: ["showWallpaper": true])
        wasEnabled = enabled
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                  NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                  NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.evaluateSoon() }
        }
        for (n, sleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.willSleepNotification, true),
                           (NSWorkspace.sessionDidResignActiveNotification, true),
                           (NSWorkspace.screensDidWakeNotification, false), (NSWorkspace.didWakeNotification, false),
                           (NSWorkspace.sessionDidBecomeActiveNotification, false)] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.asleep = sleep; self?.evaluateSoon() }
        }
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true; self?.evaluateSoon() }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false; self?.evaluateSoon() }
        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, let w = n.object as? NSWindow, self.surfaces.contains(where: { $0.window === w }) else { return }
            self.evaluateSoon()
        }
        // yabairc already pings NotchDock on window events (created, moved, resized, closed...).
        notify_register_dispatch("com.eric.notchdock.yabai", &yabaiToken, .main) { [weak self] _ in self?.evaluateSoon() }
        // plugging in / unplugging and Low Power Mode change the frame rate rules
        notify_register_dispatch("com.apple.system.powersources.source", &powerToken, .main) { [weak self] _ in self?.evaluateSoon() }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in self?.evaluateSoon() }
        // The Settings toggle writes "showWallpaper"; react without a timer.
        defaultsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.enabled != self.wasEnabled else { return }
            self.wasEnabled = self.enabled
            self.reposition()
        }
        reposition()
    }

    /// (Re)create one desktop-level window per screen. Call when the screen layout changes.
    func reposition() {
        stopTimer()
        surfaces.forEach { $0.window.orderOut(nil) }
        surfaces = []
        guard enabled, let renderer else { return }
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else { continue }
            let f = screen.frame
            let w = NSWindow(contentRect: f, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = Self.level
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            w.ignoresMouseEvents = true
            w.isOpaque = true
            w.hasShadow = false
            w.backgroundColor = NSColor(srgbRed: 0x12 / 255.0, green: 0x0b / 255.0, blue: 0x2e / 255.0, alpha: 1)
            w.isReleasedWhenClosed = false
            w.animationBehavior = .none
            let layer = CAMetalLayer()
            layer.device = renderer.device
            layer.pixelFormat = .bgra8Unorm
            layer.framebufferOnly = true
            layer.isOpaque = true
            layer.magnificationFilter = .nearest
            layer.minificationFilter = .nearest
            layer.contentsGravity = .resize
            layer.drawableSize = CGSize(width: ceil(f.width / Self.pixelSize), height: ceil(f.height / Self.pixelSize))
            let view = NSView(frame: NSRect(origin: .zero, size: f.size))
            view.wantsLayer = true
            view.layer = layer
            layer.frame = view.bounds
            w.contentView = view
            w.setFrame(f, display: false)
            w.orderFrontRegardless()
            surfaces.append(Surface(window: w, layer: layer, displayID: id))
        }
        evaluate()
    }

    // MARK: visibility

    private func evaluateSoon() {
        evalWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.evaluate() }
        evalWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: w)   // let a burst of window events settle
    }

    /// Decide per screen whether the wallpaper shows, then run or stop the frame timer.
    private func evaluate() {
        guard !surfaces.isEmpty else { stopTimer(); return }
        let dark = asleep || locked
        let windows = dark ? [] : Self.windowRects()
        for s in surfaces {
            let was = s.covered
            let bounds = CGDisplayBounds(s.displayID)
            var area: CGFloat = 0
            for r in windows {
                let i = r.intersection(bounds)
                if !i.isNull { area += i.width * i.height }
            }
            // Hidden (asleep, locked, occluded): stop. Mostly covered by windows: keep moving slowly,
            // because translucent terminals and the gaps between tiles still show the scene.
            s.covered = dark || !s.window.occlusionState.contains(.visible)
            s.mostlyCovered = area >= Self.coveredFraction * bounds.width * bounds.height
            s.coverage = area / max(1, bounds.width * bounds.height)
            if (was && !s.covered) || !s.drawn { draw(s) }   // one fresh frame when it comes back into view
            if was != s.covered || ProcessInfo.processInfo.environment["WALL_DEBUG"] != nil {
                Self.log("display \(s.displayID): covered=\(s.covered) mostly=\(s.mostlyCovered) dark=\(dark) visible=\(s.window.occlusionState.contains(.visible)) area=\(Int(area)) of \(Int(bounds.width * bounds.height)) windows=\(windows.count)")
            }
        }
        // Battery: every animated frame also makes the window server redraw whatever sits on top,
        // so on battery the scene only moves while a real part of the desktop is open, and in
        // Low Power Mode it is a still picture.
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        let battery = Self.onBattery()
        let animate = surfaces.contains { !$0.covered && !(battery && $0.mostlyCovered) } && !saving
        if animate { startTimer() } else { stopTimer() }   // startTimer re-checks the rate
    }

    /// State changes go to ~/.cache/notchdock/wallpaper.log (same folder as the Wi-Fi debug log).
    static func log(_ msg: String) {
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/notchdock/wallpaper.log")
        let line = "\(Date()) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try? line.write(to: url, atomically: true, encoding: .utf8) }
    }

    /// On-screen normal windows (layer 0) of other apps, in global top-left coordinates.
    private static func windowRects() -> [CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = getpid()
        var out: [CGRect] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  (w[kCGWindowOwnerPID as String] as? pid_t) != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05,
                  (w[kCGWindowOwnerName as String] as? String) != "Edges",   // outline overlays doubled every window's area
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let r = CGRect(dictionaryRepresentation: b as CFDictionary),
                  r.width > 60, r.height > 60 else { continue }
            out.append(r)
        }
        return out
    }

    private static func onBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type != kIOPMACPowerKey
    }

    // MARK: frames

    private func startTimer() {
        let open = surfaces.contains { !$0.covered && !$0.mostlyCovered }
        // Only the gaps between windows show (95%+ covered): 4 frames a second is plenty there.
        let slivers = !open && surfaces.allSatisfy { $0.covered || $0.coverage >= 0.95 }
        let fps: Double = slivers ? 4 : !open ? 8 : Self.onBattery() ? 8 : Self.frameRate
        if timer != nil, fps == timerFPS { return }
        stopTimer()
        timerFPS = fps
        let t = Timer(timeInterval: 1 / fps, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.2 / fps
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() { timer?.invalidate(); timer = nil; timerFPS = 0 }

    private func tick() {
        for s in surfaces where !s.covered { draw(s) }
    }

    private func draw(_ s: Surface) {
        guard let renderer, let drawable = s.layer.nextDrawable() else { return }
        // Scene coordinates continue across monitors: offsets are relative to the whole desktop.
        var union = CGRect.null
        for o in surfaces { union = union.union(CGDisplayBounds(o.displayID)) }
        let b = CGDisplayBounds(s.displayID)
        let p = Self.pixelSize
        let u = WallpaperRenderer.Uniforms(
            time: Float(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100000)),   // wall clock: every screen shows the same moment
            resolution: (Float(s.layer.drawableSize.width), Float(s.layer.drawableSize.height)),
            offset: (Float(floor((b.minX - union.minX) / p)), Float(floor((b.minY - union.minY) / p))),
            desktopWidth: Float(ceil(union.width / p)))
        renderer.render(to: drawable.texture, uniforms: u, present: drawable)
        s.drawn = true
    }

    // MARK: still image

    /// Write one frame of the scene as a PNG of `size` pixels, each game pixel `pixel` image pixels
    /// wide (crisp nearest-neighbour), e.g. 2560x1664 with pixel 10 for the built-in Retina display.
    /// Use it as the real macOS wallpaper so the lock screen and Mission Control match.
    @discardableResult
    static func exportStill(to url: URL, size: CGSize, pixel: Int = 10, time: Double? = nil) -> Bool {
        guard let renderer = WallpaperRenderer.shared, pixel > 0 else { return false }
        let w = Int(ceil(size.width / CGFloat(pixel))), h = Int(ceil(size.height / CGFloat(pixel)))
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let tex = renderer.device.makeTexture(descriptor: desc) else { return false }
        let t = time ?? Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100000)
        renderer.render(to: tex, uniforms: .init(time: Float(t), resolution: (Float(w), Float(h)), offset: (0, 0), desktopWidth: Float(w)),
                        present: nil, wait: true)
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        tex.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        guard let small = bytes.withUnsafeMutableBytes({ buf in
                  CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info)?.makeImage()
              }),
              let big = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: info)
        else { return false }
        big.interpolationQuality = .none
        // Anchor the top-left like the live wallpaper; a partial game pixel falls off the bottom/right.
        big.draw(small, in: CGRect(x: 0, y: size.height - CGFloat(h * pixel), width: CGFloat(w * pixel), height: CGFloat(h * pixel)))
        guard let image = big.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        do { try png.write(to: url); return true } catch { return false }
    }
}

/// The Metal side: compiles the translated shader once and draws a full-screen triangle with it.
final class WallpaperRenderer {
    static let shared: WallpaperRenderer? = WallpaperRenderer()

    struct Uniforms {
        var time: Float
        var resolution: (Float, Float)
        var offset: (Float, Float)
        var desktopWidth: Float
    }

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState

    private init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let lib = try device.makeLibrary(source: wallpaperShaderSource, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "lumen_vertex")
            d.fragmentFunction = lib.makeFunction(name: "main0")
            d.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch {
            NSLog("NotchDock wallpaper: shader failed to compile: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    func render(to texture: MTLTexture, uniforms u: Uniforms, present: CAMetalDrawable?, wait: Bool = false) {
        // std140 block of pixel.frag: mat4 qt_Matrix (0), qt_Opacity (64), time (68), resolution (72),
        // offset (80), desktopWidth (88); 96 bytes.
        var data = [Float](repeating: 0, count: 24)
        data[0] = 1; data[5] = 1; data[10] = 1; data[15] = 1
        data[16] = 1
        data[17] = u.time
        data[18] = u.resolution.0; data[19] = u.resolution.1
        data[20] = u.offset.0; data[21] = u.offset.1
        data[22] = u.desktopWidth
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let cmd = queue.makeCommandBuffer(), let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&data, length: data.count * MemoryLayout<Float>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        if let present { cmd.present(present) }
        cmd.commit()
        if wait { cmd.waitUntilCompleted() }
    }
}

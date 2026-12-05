// Lumen Shot for macOS: drag over part of the screen and it is copied to the
// clipboard. A port of lumen/screenshot/lumen-shot.py (PySide6), same look.
//
// Opt+Shift+S (skhd) runs lumen-shot.sh, which builds and runs this. The
// screen is frozen and dimmed; drag a box (gold pixel frame, live size label)
// and let go: the area goes to the clipboard as a PNG at full Retina
// resolution and the overlay disappears. Nothing is saved, nothing pops up.
//
//   drag            select an area (on one monitor)
//   click           take that whole monitor
//   Esc / right     cancel
//
// Testing aids (never grab the screen or touch the clipboard):
//   --preview OUT.png [--hover]   render the overlay with a fake selection
//                                 (or the idle crosshair + hint) to a PNG
//   --selftest                    capture, crop a fixed rect, write a temp PNG
//                                 and check its pixel size
//
// Build: swiftc -O lumen-shot.swift -o lumen-shot   (Command Line Tools only)

import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: palette (Lumen: plasma/topbar/contents/ui/lumen.js)

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}
let INK: UInt32 = 0x0d0821, PANEL: UInt32 = 0x21183f, LAVENDER: UInt32 = 0xb9a6ff
let GOLD: UInt32 = 0xffc857, GOLD_SHINE: UInt32 = 0xfff1b8, TEXT: UInt32 = 0xf4efff, TEXT_DIM: UInt32 = 0xcbbfff

let hudFont: CTFont = {
    let f = NSFont(name: "Silkscreen-Regular", size: 16) ?? NSFont(name: "Silkscreen", size: 16)
        ?? NSFont.monospacedSystemFont(ofSize: 14, weight: .bold)
    return f as CTFont
}()

// MARK: capture

/// One frozen image per screen, at native resolution, in NSScreen.screens order.
/// Uses /usr/sbin/screencapture: it needs only the Screen Recording permission
/// the launching app (skhd / the terminal) already has, and CGDisplayCreateImage
/// is gone from the macOS 15+ SDK.
func captureScreens() -> [CGImage]? {
    let screens = NSScreen.screens
    let dir = NSTemporaryDirectory()
    let paths = screens.indices.map { "\(dir)lumen-shot-\(getpid())-\($0).tiff" }
    defer { paths.forEach { try? FileManager.default.removeItem(atPath: $0) } }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-t", "tiff"] + paths   // one file per display, main first
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { return nil }
    var loaded: [CGImage] = []
    for path in paths {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        loaded.append(img)
    }
    // screencapture's display order should be ours; if sizes disagree, match by pixel size.
    var out: [CGImage] = []
    var pool = loaded
    for (i, s) in screens.enumerated() {
        let want = Int((s.frame.width * s.backingScaleFactor).rounded())
        if i < pool.count, pool[i].width == want { out.append(pool[i]); continue }
        if let j = pool.firstIndex(where: { $0.width == want }) { out.append(pool[j]); pool.swapAt(i, j); continue }
        out.append(loaded[min(i, loaded.count - 1)])
    }
    return out
}

/// The frozen image with the ink wash and faint scanlines (the pixel-screen look).
func dimmed(_ src: CGImage) -> CGImage {
    let w = src.width, h = src.height
    guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                            space: src.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return src }
    c.draw(src, in: CGRect(x: 0, y: 0, width: w, height: h))
    c.setShouldAntialias(false)
    c.setFillColor(rgb(INK, 150.0 / 255))
    c.fill(CGRect(x: 0, y: 0, width: w, height: h))
    c.setFillColor(rgb(INK, 60.0 / 255))
    let step = max(2, Int((4.0 * Double(w) / 2560).rounded()))
    var y = 0
    while y < h {
        c.fill(CGRect(x: 0, y: h - y - step / 2, width: w, height: step / 2))
        y += step
    }
    return c.makeImage() ?? src
}

func pngData(_ image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(dst, image, nil)
    return CGImageDestinationFinalize(dst) ? data as Data : nil
}

/// Selection in view points (top-left origin) -> crop of the frozen image in pixels.
func crop(_ image: CGImage, _ r: CGRect, scale: CGFloat) -> CGImage? {
    let px = CGRect(x: (r.minX * scale).rounded(), y: (r.minY * scale).rounded(),
                    width: (r.width * scale).rounded(), height: (r.height * scale).rounded())
    return image.cropping(to: px)
}

// MARK: drawing (integer points, top-left origin, like the Qt original)

struct OverlayState {
    var fade: CGFloat = 1
    var sel: CGRect? = nil       // drawn while dragging
    var cursor: CGPoint? = nil   // crosshair + hint while idle
}

func fill(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: CGColor) {
    c.setFillColor(color)
    c.fill(CGRect(x: x, y: y, width: w, height: h))
}

/// A t-point-thick square frame just inside rect r.
func frame(_ c: CGContext, _ r: CGRect, _ t: CGFloat, _ color: CGColor) {
    fill(c, r.minX, r.minY, r.width, t, color)
    fill(c, r.minX, r.maxY - t, r.width, t, color)
    fill(c, r.minX, r.minY, t, r.height, color)
    fill(c, r.maxX - t, r.minY, t, r.height, color)
}

/// Lumen HUD box: ink outline, gold border, panel fill.
func pixelBox(_ c: CGContext, _ r: CGRect) {
    c.setFillColor(rgb(INK)); c.fill(r)
    c.setFillColor(rgb(GOLD)); c.fill(r.insetBy(dx: 2, dy: 2))
    c.setFillColor(rgb(PANEL)); c.fill(r.insetBy(dx: 4, dy: 4))
}

func textWidth(_ s: String) -> CGFloat {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: hudFont]))
    return CTLineGetTypographicBounds(line, nil, nil, nil).rounded(.up)
}

/// Text with its left edge at x, vertically centred in box, hard-edged.
func drawText(_ c: CGContext, _ s: String, x: CGFloat, in box: CGRect, _ color: CGColor) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(
        string: s, attributes: [.font: hudFont, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color]))
    let asc = CTFontGetAscent(hudFont), desc = CTFontGetDescent(hudFont)
    let base = (box.minY + (box.height - (asc + desc)) / 2 + asc).rounded()
    c.saveGState()
    c.setShouldAntialias(false)
    c.setShouldSmoothFonts(false)
    c.setAllowsFontSubpixelPositioning(false)
    c.setShouldSubpixelPositionFonts(false)
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    c.textPosition = CGPoint(x: x.rounded(), y: base)
    CTLineDraw(line, c)
    c.restoreGState()
}

func drawImage(_ c: CGContext, _ img: CGImage, _ size: CGSize, alpha: CGFloat = 1, clip: CGRect? = nil) {
    c.saveGState()
    if let clip { c.clip(to: clip) }
    c.setAlpha(alpha)
    c.interpolationQuality = .none
    c.translateBy(x: 0, y: size.height)
    c.scaleBy(x: 1, y: -1)
    c.draw(img, in: CGRect(origin: .zero, size: size))
    c.restoreGState()
}

func paintFrame(_ c: CGContext, _ r: CGRect) {
    frame(c, r.insetBy(dx: -4, dy: -4), 2, rgb(INK))
    frame(c, r.insetBy(dx: -2, dy: -2), 2, rgb(GOLD))
    // Chunky corner brackets.
    let o = r.insetBy(dx: -6, dy: -6)
    let n = min(16, max(8, floor(min(r.width, r.height) / 3))), t: CGFloat = 4
    for (cx, sx) in [(o.minX, 1), (o.maxX, -1)] {
        for (cy, sy) in [(o.minY, 1), (o.maxY, -1)] {
            for (color, grow) in [(rgb(INK), CGFloat(2)), (rgb(GOLD_SHINE), CGFloat(0))] {
                let x0 = sx > 0 ? cx : cx - n, y0 = sy > 0 ? cy : cy - n
                let xt = sx > 0 ? cx : cx - t, yt = sy > 0 ? cy : cy - t
                fill(c, x0 - grow, yt - grow, n + 2 * grow, t + 2 * grow, color)
                fill(c, xt - grow, y0 - grow, t + 2 * grow, n + 2 * grow, color)
            }
        }
    }
}

func paintLabel(_ c: CGContext, _ r: CGRect, _ size: CGSize, scale: CGFloat) {
    let text = "\(Int((r.width * scale).rounded())) x \(Int((r.height * scale).rounded()))"
    let tw = textWidth(text)
    let w = tw + 20, h: CGFloat = 32
    let x = min(max(r.minX - 6, 4), size.width - w - 4)
    var y = r.maxY - 1 + 14
    if y + h > size.height - 4 { y = r.minY - 14 - h }
    if y < 4 { y = r.maxY - 1 - h - 10 }
    let box = CGRect(x: x, y: y, width: w, height: h)
    pixelBox(c, box)
    drawText(c, text, x: box.minX + (w - tw) / 2, in: box, rgb(TEXT))
}

func paintCrosshair(_ c: CGContext, _ p: CGPoint, _ size: CGSize) {
    let color = rgb(LAVENDER, 170.0 / 255)
    var x: CGFloat = 0
    while x < size.width { if abs(x - p.x) > 24 { fill(c, x, p.y - 1, 6, 2, color) }; x += 12 }
    var y: CGFloat = 0
    while y < size.height { if abs(y - p.y) > 24 { fill(c, p.x - 1, y, 2, 6, color) }; y += 12 }
}

func paintHint(_ c: CGContext, _ size: CGSize) {
    let parts: [(String, UInt32)] = [("DRAG", GOLD), (" to snap   ", TEXT_DIM), ("CLICK", GOLD),
                                     (" whole screen   ", TEXT_DIM), ("ESC", GOLD), (" cancel", TEXT_DIM)]
    let widths = parts.map { textWidth($0.0) }
    let w = widths.reduce(0, +) + 32
    let box = CGRect(x: floor((size.width - w) / 2), y: size.height - 76, width: w, height: 36)
    pixelBox(c, box)
    var x = box.minX + 16
    for (i, part) in parts.enumerated() {
        drawText(c, part.0, x: x, in: box, rgb(part.1))
        x += widths[i]
    }
}

/// The whole overlay. `c` has a top-left origin, one unit = one point.
func paintOverlay(_ c: CGContext, size: CGSize, frozen: CGImage, dim: CGImage, scale: CGFloat, state: OverlayState) {
    c.setShouldAntialias(false)
    if state.fade < 1 { drawImage(c, frozen, size) }
    drawImage(c, dim, size, alpha: state.fade)
    if let r = state.sel, r.width > 0, r.height > 0 {
        drawImage(c, frozen, size, clip: r)
        paintFrame(c, r)
        paintLabel(c, r, size, scale: scale)
    } else if let p = state.cursor {
        paintCrosshair(c, p, size)
        paintHint(c, size)
    }
}

/// Only the small moving parts (frame, size label, crosshair, hint). The live overlay shows the
/// screen images as GPU layers and repaints just this on each mouse move.
func paintHud(_ c: CGContext, size: CGSize, scale: CGFloat, state: OverlayState) {
    c.setShouldAntialias(false)
    if let r = state.sel, r.width > 0, r.height > 0 {
        paintFrame(c, r)
        paintLabel(c, r, size, scale: scale)
    } else if let p = state.cursor {
        paintCrosshair(c, p, size)
        paintHint(c, size)
    }
}

/// The frozen screen, its dimmed copy and the undimmed selection, as layers: moving the
/// selection only moves a mask, nothing is redrawn.
final class ImageView: NSView {
    let dimLayer = CALayer(), selLayer = CALayer(), hole = CALayer()
    init(frame: NSRect, frozen: CGImage, dim: CGImage) {
        super.init(frame: frame)
        let root = CALayer()
        layer = root
        wantsLayer = true
        for (l, img) in [(root, frozen), (dimLayer, dim), (selLayer, frozen)] {
            l.contents = img
            l.contentsGravity = .resize
            l.magnificationFilter = .nearest
            l.minificationFilter = .nearest
            l.frame = CGRect(origin: .zero, size: frame.size)
            l.actions = ["position": NSNull(), "bounds": NSNull(), "hidden": NSNull(), "contents": NSNull()]
        }
        hole.backgroundColor = CGColor(gray: 0, alpha: 1)
        hole.actions = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull()]
        selLayer.mask = hole
        selLayer.isHidden = true
        root.addSublayer(dimLayer)
        root.addSublayer(selLayer)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// `r` has a top-left origin, like the overlay's own coordinates.
    func select(_ r: CGRect?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        if let r, r.width > 0, r.height > 0 {
            hole.frame = CGRect(x: r.minX, y: bounds.height - r.maxY, width: r.width, height: r.height)
            selLayer.isHidden = false
        } else { selLayer.isHidden = true }
        CATransaction.commit()
    }

    /// The dimming slides in over the plain frozen screen: 140 ms, ease out.
    func fadeIn() {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 0; a.toValue = 1; a.duration = 0.14
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dimLayer.add(a, forKey: "fade")
    }
}

/// Chunky gold crosshair with an ink outline and an open centre (33 x 33, hot spot 16,16).
func paintCursor(_ c: CGContext) {
    let size: CGFloat = 33, mid: CGFloat = 16
    c.setShouldAntialias(false)
    for (color, half, inset) in [(rgb(INK), CGFloat(2), CGFloat(0)), (rgb(GOLD), CGFloat(1), CGFloat(1))] {
        for (a, b) in [(inset, mid - 4 - inset), (mid + 5 + inset, size - inset)] {
            fill(c, a, mid - half, b - a, half * 2 + 1, color)   // horizontal arm
            fill(c, mid - half, a, half * 2 + 1, b - a, color)   // vertical arm
        }
    }
    fill(c, mid - 1, mid - 1, 3, 3, rgb(INK))
    fill(c, mid, mid, 1, 1, rgb(GOLD_SHINE))
}

func pixelCursor() -> NSCursor {
    let img = NSImage(size: NSSize(width: 33, height: 33), flipped: true) { _ in
        if let c = NSGraphicsContext.current?.cgContext { paintCursor(c) }
        return true
    }
    return NSCursor(image: img, hotSpot: NSPoint(x: 16, y: 16))
}

// MARK: overlay window

final class Shot {
    var overlays: [OverlayView] = []
    var done = false

    func hover(_ from: OverlayView) {
        for o in overlays where o !== from && o.state.cursor != nil && o.anchor == nil {
            o.state.cursor = nil
            o.needsDisplay = true
        }
    }

    func finish(_ view: OverlayView, _ r: CGRect) {
        if done { return }
        done = true
        overlays.forEach { $0.window?.orderOut(nil) }
        if let img = crop(view.frozen, r, scale: view.scale), let png = pngData(img) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(png, forType: .png)
        }
        quit()
    }

    func quit() {
        done = true
        NSApp.terminate(nil)
    }
}

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class OverlayView: NSView {
    let shot: Shot
    let frozen: CGImage
    let images: ImageView
    let scale: CGFloat
    let cursor = pixelCursor()
    var state = OverlayState(fade: 1) { didSet { images.select(state.sel) } }
    var anchor: CGPoint?
    var pressed = false

    init(shot: Shot, frame: NSRect, frozen: CGImage) {
        self.shot = shot
        self.frozen = frozen
        self.images = ImageView(frame: frame, frozen: frozen, dim: dimmed(frozen))
        self.scale = CGFloat(frozen.width) / frame.width
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }
    override func cursorUpdate(with event: NSEvent) { cursor.set() }

    func startFade() { images.fadeIn() }

    override func draw(_ dirtyRect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        paintHud(c, size: bounds.size, scale: scale, state: state)
    }

    func point(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x.rounded(), 0), bounds.width), y: min(max(p.y.rounded(), 0), bounds.height))
    }

    func select(_ a: CGPoint, _ b: CGPoint) {
        state.sel = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    override func mouseDown(with e: NSEvent) {
        pressed = true
        anchor = point(e)
        state.sel = CGRect(origin: anchor!, size: .zero)
        needsDisplay = true
    }

    func moved(_ e: NSEvent) {
        let p = point(e)
        state.cursor = p
        shot.hover(self)
        if pressed, let a = anchor { select(a, p) }
        cursor.set()
        needsDisplay = true
    }
    override func mouseMoved(with e: NSEvent) { moved(e) }
    override func mouseDragged(with e: NSEvent) { moved(e) }
    override func mouseEntered(with e: NSEvent) { window?.makeKey(); moved(e) }

    override func mouseUp(with e: NSEvent) {
        guard pressed, let a = anchor else { return }
        select(a, point(e))
        let s = state.sel ?? .zero
        shot.finish(self, s.width >= 4 && s.height >= 4 ? s : bounds)
    }

    override func mouseExited(with e: NSEvent) {
        if anchor == nil { state.cursor = nil; needsDisplay = true }
    }

    override func rightMouseDown(with e: NSEvent) { shot.quit() }

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53 { shot.quit() }                       // Esc
        else if e.keyCode == 36 || e.keyCode == 76,              // Return / Enter
                anchor != nil, let s = state.sel, s.width > 0 { shot.finish(self, s) }
    }
    override func cancelOperation(_ sender: Any?) { shot.quit() }
}

// MARK: modes

func writePNG(_ image: CGImage, _ path: String) -> Bool {
    guard let d = pngData(image) else { return false }
    return (try? d.write(to: URL(fileURLWithPath: path))) != nil
}

/// Renders the overlay (and, in the corner, the cursor at 4x) to a PNG. No window, no input.
func preview(_ out: String, hover: Bool) -> Int32 {
    guard let screen = NSScreen.screens.first, let frozen = captureScreens()?.first else {
        fputs("lumen-shot: screen capture failed\n", stderr); return 1
    }
    let size = screen.frame.size, scale = CGFloat(frozen.width) / size.width
    guard let c = CGContext(data: nil, width: frozen.width, height: frozen.height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { return 1 }
    c.translateBy(x: 0, y: CGFloat(frozen.height))
    c.scaleBy(x: scale, y: -scale)
    var state = OverlayState()
    let mid = CGPoint(x: floor(size.width / 2), y: floor(size.height / 2))
    if hover { state.cursor = mid } else {
        state.sel = CGRect(x: floor(size.width * 0.28), y: floor(size.height * 0.24), width: 520, height: 300)
    }
    paintOverlay(c, size: size, frozen: frozen, dim: dimmed(frozen), scale: scale, state: state)
    c.saveGState()   // the mouse cursor, where it would be
    let at = hover ? mid : CGPoint(x: state.sel!.maxX, y: state.sel!.maxY)
    c.translateBy(x: at.x - 16, y: at.y - 16)
    paintCursor(c)
    c.restoreGState()
    guard let img = c.makeImage(), writePNG(img, out) else { return 1 }
    print("lumen-shot: preview \(img.width)x\(img.height) -> \(out)")
    return 0
}

/// Capture, crop a fixed 200 x 120 pt rect, write it to a temp PNG, check the pixel size.
func selftest() -> Int32 {
    guard let screen = NSScreen.screens.first, let shots = captureScreens(), let frozen = shots.first else {
        fputs("lumen-shot: screen capture failed\n", stderr); return 1
    }
    var ok = shots.count == NSScreen.screens.count
    for (i, s) in NSScreen.screens.enumerated() where i < shots.count {
        let want = Int((s.frame.width * s.backingScaleFactor).rounded())
        print("screen \(i): \(Int(s.frame.width))x\(Int(s.frame.height)) pt @\(s.backingScaleFactor)x, captured \(shots[i].width)x\(shots[i].height) px")
        ok = ok && shots[i].width == want
    }
    let scale = CGFloat(frozen.width) / screen.frame.width
    let r = CGRect(x: 100, y: 100, width: 200, height: 120)
    let out = NSTemporaryDirectory() + "lumen-shot-selftest.png"
    guard let img = crop(frozen, r, scale: scale), writePNG(img, out) else { print("FAIL: crop/write"); return 1 }
    let ew = Int(200 * screen.backingScaleFactor), eh = Int(120 * screen.backingScaleFactor)
    ok = ok && img.width == ew && img.height == eh
    let whole = crop(frozen, CGRect(origin: .zero, size: screen.frame.size), scale: scale)
    ok = ok && whole?.width == frozen.width && whole?.height == frozen.height
    print("crop 200x120 pt -> \(img.width)x\(img.height) px (expected \(ew)x\(eh)), whole screen -> \(whole?.width ?? 0)x\(whole?.height ?? 0)")
    print("wrote \(out)")
    print("screen recording permission (preflight): \(CGPreflightScreenCaptureAccess())")
    print(ok ? "PASS" : "FAIL")
    return ok ? 0 : 1
}

func run() -> Int32 {
    // One at a time: a second press while selecting does nothing.
    let lock = open(NSTemporaryDirectory() + "lumen-shot.lock", O_CREAT | O_WRONLY, 0o600)
    if lock >= 0, flock(lock, LOCK_EX | LOCK_NB) != 0 { return 0 }

    // First use from a new launcher: this makes macOS show its permission prompt.
    if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
    guard let shots = captureScreens() else {
        fputs("lumen-shot: screen capture failed\n", stderr)
        return 1
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let shot = Shot()
    for (i, screen) in NSScreen.screens.enumerated() where i < shots.count {
        let win = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        win.isOpaque = true
        win.hasShadow = false
        win.animationBehavior = .none
        win.isReleasedWhenClosed = false
        win.acceptsMouseMovedEvents = true
        win.title = "Lumen Shot"
        let view = OverlayView(shot: shot, frame: NSRect(origin: .zero, size: screen.frame.size), frozen: shots[i])
        let box = NSView(frame: view.frame)
        box.addSubview(view.images)
        box.addSubview(view)
        win.contentView = box
        win.setFrame(screen.frame, display: true)
        shot.overlays.append(view)
        win.orderFrontRegardless()
        win.makeFirstResponder(view)
    }
    app.activate(ignoringOtherApps: true)
    // Key window = the screen under the pointer; show its crosshair straight away.
    let mouse = NSEvent.mouseLocation
    let under = shot.overlays.first { $0.window?.frame.contains(mouse) ?? false } ?? shot.overlays.first
    if let v = under, let w = v.window {
        w.makeKeyAndOrderFront(nil)
        let p = v.convert(w.convertPoint(fromScreen: mouse), from: nil)
        v.state.cursor = CGPoint(x: p.x.rounded(), y: p.y.rounded())
        v.cursor.set()
    }
    shot.overlays.forEach { $0.startFade() }
    app.run()
    return 0
}

let args = Array(CommandLine.arguments.dropFirst())
if let i = args.firstIndex(of: "--preview"), i + 1 < args.count {
    exit(preview(args[i + 1], hover: args.contains("--hover")))
} else if args.contains("--selftest") {
    exit(selftest())
} else if args.contains("--help") || args.contains("-h") {
    print("usage: lumen-shot [--preview OUT.png [--hover] | --selftest]")
    exit(0)
} else {
    exit(run())
}

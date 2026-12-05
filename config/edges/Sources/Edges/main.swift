// Edges: a light replacement for JankyBorders (borders).
//
// Draws an outline around the focused window (and, with inactive=on, a dimmer one around the
// other windows). Each outline is a borderless, click-through window holding a single CALayer
// with only borderWidth/cornerRadius set. The compositor draws that border itself, so there is
// no bitmap the size of the window (that bitmap is what made borders use 100-250 MB).
//
// Speed: changes come straight from the window server (SkyLight notifications, the same
// source borders uses), so the outline follows within a frame:
//   806 window moved, 807 resized, 808/811 reordered, 1325/1326 window created/closed on a
//   desktop, 1508 front app changed, 1308 focus changed (found by probing macOS 27).
// Accessibility answers "which window is focused" (popups and sheets keep their parent's outline;
// Accessibility is asked only when focus may have changed, not on every window event).
// Each outline is moved onto its window's own desktop, so switching desktops hides or shows
// it with no delay and nothing is left behind on an empty desktop.
//
// Options (borders-style key=value arguments):
//   width=3  radius=16  active_color=0xffe2e2e3  inactive_color=0xff414550  inactive=off
//   ignore=Telegram,Other App   apps Edges leaves completely alone (no outline, no events, no
//                               Accessibility calls), for apps whose menus glitch with it
import AppKit
import ApplicationServices

// MARK: Private window-server calls (stable for years; yabai and borders rely on them)

typealias SLSProc = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void
@_silgen_name("SLSMainConnectionID") func SLSMainConnectionID() -> Int32
@_silgen_name("SLSRegisterConnectionNotifyProc")
func SLSRegisterConnectionNotifyProc(_ cid: Int32, _ proc: SLSProc, _ event: UInt32, _ ctx: UnsafeMutableRawPointer?) -> Int32
@_silgen_name("SLSRequestNotificationsForWindows")
func SLSRequestNotificationsForWindows(_ cid: Int32, _ wids: UnsafePointer<UInt32>, _ count: Int32) -> Int32
@_silgen_name("SLSCopySpacesForWindows")
func SLSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ wids: CFArray) -> Unmanaged<CFArray>?
@_silgen_name("SLSMoveWindowsToManagedSpace")
func SLSMoveWindowsToManagedSpace(_ cid: Int32, _ wids: CFArray, _ sid: UInt64)
@_silgen_name("SLSSpaceGetType")
func SLSSpaceGetType(_ cid: Int32, _ sid: UInt64) -> Int32   // 0 = normal desktop, 4 = full-screen app
@_silgen_name("_AXUIElementGetWindow")
func _AXUIElementGetWindow(_ el: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

let cid = SLSMainConnectionID()
func spaceOf(_ wid: CGWindowID) -> UInt64? {
    (SLSCopySpacesForWindows(cid, 0x7, [NSNumber(value: wid)] as CFArray)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
}

// MARK: Options

func colour(_ s: String) -> NSColor {
    let v = UInt32(s.hasPrefix("0x") ? String(s.dropFirst(2)) : s, radix: 16) ?? 0xffffffff
    return NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                   blue: CGFloat(v & 0xff) / 255, alpha: CGFloat(v >> 24) / 255)
}
var opts: [String: String] = ["width": "3", "radius": "16", "active_color": "0xffe2e2e3",
                              "inactive_color": "0xff414550", "inactive": "off"]
for a in CommandLine.arguments.dropFirst() {
    let kv = a.split(separator: "=", maxSplits: 1).map(String.init)
    if kv.count == 2 { opts[kv[0]] = kv[1] }
}
let width = CGFloat(Double(opts["width"]!) ?? 3)
let radius = CGFloat(Double(opts["radius"]!) ?? 16)
let activeColour = colour(opts["active_color"]!).cgColor
let inactiveColour = colour(opts["inactive_color"]!).cgColor
let showInactive = opts["inactive"] == "on"
let ignoredApps = Set((opts["ignore"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
let skipOwners: Set<String> = Set(["Window Server", "Dock", "NotchDock", "borders", "Edges", "screencaptureui"]).union(ignoredApps)
func isIgnored(_ a: NSRunningApplication?) -> Bool { ignoredApps.contains(a?.localizedName ?? "") }
let myPID = ProcessInfo.processInfo.processIdentifier

// MARK: Outline windows

final class Outline {
    let window: NSWindow
    let layer = CALayer()
    var active: Bool?
    var frame = CGRect.zero
    var space: UInt64 = 0

    init() {
        window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = [.managed, .ignoresCycle]   // never on full-screen desktops
        let view = NSView()
        view.wantsLayer = true
        view.layer = layer
        layer.borderWidth = width
        layer.cornerRadius = radius + width
        layer.cornerCurve = .continuous
        layer.actions = ["borderColor": NSNull(), "bounds": NSNull(), "position": NSNull()]
        window.contentView = view
    }

    func show(around cg: CGRect, above wid: CGWindowID, active: Bool, flip: CGFloat, restack: Bool) {
        // CG window bounds are top-left based; AppKit frames are bottom-left based.
        let f = CGRect(x: cg.minX - width, y: flip - cg.maxY - width,
                       width: cg.width + 2 * width, height: cg.height + 2 * width)
        if f != frame { window.setFrame(f, display: false); frame = f }
        if active != self.active { layer.borderColor = active ? activeColour : inactiveColour; self.active = active }
        // Live on the same desktop as the window, so desktop switches need no work from us.
        var needsOrder = restack || !window.isVisible
        if let s = spaceOf(wid), s != space {
            SLSMoveWindowsToManagedSpace(cid, [NSNumber(value: window.windowNumber)] as CFArray, s)
            space = s
            needsOrder = true
        }
        // Re-stacking only when something changed the order: doing it on every sync churned the
        // window server while apps opened menus (Telegram's right-click menu glitched).
        if needsOrder { window.order(.above, relativeTo: Int(wid)) }
    }

    func hide() { window.orderOut(nil); frame = .zero }
}

// MARK: Which window has focus

let axTrusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
// nil = Accessibility unavailable (fall back to a guess); 0 = the focused window is not a normal
// window (popup, sheet, panel), so outline nothing.
var focusedID: CGWindowID?
var focusDirty = true

func readFocusedWindow() -> CGWindowID? {
    let frontApp = NSWorkspace.shared.frontmostApplication
    if isIgnored(frontApp) { return 0 }   // never talk to an ignored app; it gets no outline anyway
    guard axTrusted, let pid = frontApp?.processIdentifier else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.2)
    var w: CFTypeRef?
    guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &w) == .success,
          let w, CFGetTypeID(w) == AXUIElementGetTypeID() else { return 0 }
    let win = w as! AXUIElement
    var sub: CFTypeRef?
    if AXUIElementCopyAttributeValue(win, kAXSubroleAttribute as CFString, &sub) == .success,
       let sub = sub as? String, sub != kAXStandardWindowSubrole as String { return 0 }
    var id: CGWindowID = 0
    return _AXUIElementGetWindow(win, &id) == .success ? id : nil
}

// MARK: Sync

var outlines: [CGWindowID: Outline] = [:]
var spare: [Outline] = []
var watched: [UInt32] = []

func sync() {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                kCGNullWindowID) as? [[String: Any]] else { return }
    let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
    if focusDirty {
        let f = readFocusedWindow()
        // A menu, popover or sheet took focus: keep outlining the window it belongs to rather
        // than dropping the outline and redrawing it when the menu closes.
        let keep = f == 0 && focusedID.map { prev in prev != 0 && list.contains {
            ($0[kCGWindowNumber as String] as? CGWindowID) == prev && ($0[kCGWindowOwnerPID as String] as? pid_t) == front } } == true
        if !keep { focusedID = f }
        focusDirty = false
    }
    let restack = restackPending; restackPending = false
    let flip = NSScreen.screens.first?.frame.maxY ?? 0
    // Screen rectangles in CG (top-left) coordinates: a window filling one is full screen and
    // gets no outline (it would show as a white edge around a full-screen video or app).
    let screenRects = NSScreen.screens.map { CGRect(x: $0.frame.minX, y: flip - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) }
    var seen = Set<CGWindowID>()
    var all: [UInt32] = []
    var activeFound = false
    var inFront: [CGRect] = []   // windows already passed: the list runs front to back
    for info in list {
        guard (info[kCGWindowLayer as String] as? Int) == 0,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != myPID,
              let wid = info[kCGWindowNumber as String] as? CGWindowID,
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              !skipOwners.contains(info[kCGWindowOwnerName as String] as? String ?? ""),
              let b = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: b), rect.width >= 60, rect.height >= 60
        else { continue }
        all.append(wid)
        // Overlapped by any window in front of it: an inactive outline is a full rectangle, so a
        // covered edge shows as a stray line across the window on top. Tiled windows have a gap
        // and never overlap, so they keep their outline; stacked/floating ones lose it.
        let coveredByFront = inFront.contains { f in
            let i = f.intersection(rect)
            return !i.isNull && i.width > 6 && i.height > 6
        }
        inFront.append(rect)
        // Full screen: either the window sits on a full-screen app's desktop (on a notched Mac it
        // is shorter than the screen), or it covers the whole screen. Either way, no outline.
        if let sp = spaceOf(wid), SLSSpaceGetType(cid, sp) == 4 { continue }
        if screenRects.contains(where: { abs($0.minX - rect.minX) < 2 && abs($0.width - rect.width) < 2
            && rect.height >= $0.height - 60 }) { continue }
        // Without Accessibility, guess: the frontmost app's first big window (the list is front to back).
        let isActive = focusedID.map { $0 == wid }
            ?? (!activeFound && pid == front && rect.width >= 200 && rect.height >= 150)
        if isActive { activeFound = true }
        guard isActive || (showInactive && !coveredByFront) else { continue }
        seen.insert(wid)
        let o = outlines[wid] ?? spare.popLast() ?? { let n = Outline(); ownWindows.insert(UInt32(n.window.windowNumber)); return n }()
        outlines[wid] = o
        o.show(around: rect, above: wid, active: isActive, flip: flip, restack: restack)
    }
    for (wid, o) in outlines where !seen.contains(wid) {
        o.hide(); outlines[wid] = nil
        if spare.count < 8 { spare.append(o) }
    }
    // Ask the window server for move/resize/order events of every visible window.
    all.sort()
    if all != watched { watched = all; _ = SLSRequestNotificationsForWindows(cid, all, Int32(all.count)) }
}

var syncQueued = false
var restackPending = false
func requestSync(focus: Bool = false, restack: Bool = false) {
    if focus { focusDirty = true }
    if restack { restackPending = true }
    if syncQueued { return }
    syncQueued = true
    DispatchQueue.main.async { syncQueued = false; sync() }
}

// MARK: Events

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

// Our own outline windows must not trigger syncs (ordering one would loop forever).
var ownWindows = Set<UInt32>()
var settleWork: DispatchWorkItem?
let onServerEvent: SLSProc = { event, data, len, _ in
    if (806...811).contains(event), let data, len >= 4, ownWindows.contains(data.load(as: UInt32.self)) { return }
    switch event {
    case 806, 807, 1325, 1326:   // focus changes arrive as 1308/AX
        DispatchQueue.main.async {
            requestSync()
            // The window list can still report the old size while an app (Qt apps like Telegram,
            // or a yabai re-tile) finishes resizing, which left the outline at the old frame until
            // the 3 s safety timer. Look again once things have settled.
            settleWork?.cancel()
            let w = DispatchWorkItem { requestSync(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { requestSync() } }
            settleWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
        }
    case 808, 811: DispatchQueue.main.async { requestSync(restack: true) }
    default:
        DispatchQueue.main.async {
            requestSync(focus: true)
            // The front app's own focused window can settle a moment after it activates.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { requestSync(focus: true) }
        }
    }
}
for e: UInt32 in [806, 807, 808, 811, 1308, 1325, 1326, 1508] {
    _ = SLSRegisterConnectionNotifyProc(cid, onServerEvent, e, nil)
}

if !axTrusted {
    FileHandle.standardError.write("edges: no Accessibility permission yet; guessing the focused window\n".data(using: .utf8)!)
}

// Focus moving between two windows of the same app is reported through Accessibility.
var observers: [pid_t: AXObserver] = [:]
let axCallback: AXObserverCallback = { _, _, _, _ in requestSync(focus: true) }
func watch(_ a: NSRunningApplication) {
    let pid = a.processIdentifier
    guard axTrusted, a.activationPolicy == .regular, pid != myPID, observers[pid] == nil, !isIgnored(a) else { return }
    var obs: AXObserver?
    guard AXObserverCreate(pid, axCallback, &obs) == .success, let obs else { return }
    let el = AXUIElementCreateApplication(pid)
    for n in [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification] {
        AXObserverAddNotification(obs, el, n as CFString, nil)
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    observers[pid] = obs
}
NSWorkspace.shared.runningApplications.forEach(watch)

let nc = NSWorkspace.shared.notificationCenter
nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { n in
    if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { watch(a) }
    }
}
nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { n in
    if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { observers[a.processIdentifier] = nil }
    requestSync(focus: true)
}
for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
             NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
    nc.addObserver(forName: name, object: nil, queue: .main) { _ in requestSync(focus: true) }
}
NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                       object: nil, queue: .main) { _ in requestSync(focus: true) }

// Safety net; also notices a fresh Accessibility grant and restarts (launchd relaunches us).
let timer = Timer(timeInterval: 3, repeats: true) { _ in
    if !axTrusted && AXIsProcessTrusted() { exit(1) }
    requestSync(focus: true)
}
timer.tolerance = 1
RunLoop.main.add(timer, forMode: .common)

sync()
app.run()

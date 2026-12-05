import AppKit
import Combine
import SwiftUI
import notify

struct DockItem: Identifiable, Equatable {
    let id: String          // bundle id
    let name: String
    let icon: NSImage
    let url: URL?
    var isRunning: Bool
    var isPinned: Bool
    static func == (a: DockItem, b: DockItem) -> Bool {
        a.id == b.id && a.isRunning == b.isRunning && a.isPinned == b.isPinned
    }
}

final class DockModel: ObservableObject {
    @Published var items: [DockItem] = []
    @Published var frontmostID: String?
    @Published var revealed = true   // drives the slide in/out (the window itself never moves)
    let settings: Settings
    let trash = TrashModel()
    private var bag = Set<AnyCancellable>()

    init(settings: Settings) {
        self.settings = settings
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            nc.publisher(for: name).sink { [weak self] _ in self?.refresh() }.store(in: &bag)
        }
        settings.$pinnedBundleIDs.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }.store(in: &bag)
        refresh()
    }

    func refresh() {
        let ws = NSWorkspace.shared
        let running = ws.runningApplications.filter { $0.activationPolicy == .regular }
        let runningIDs = Set(running.compactMap(\.bundleIdentifier))
        var result: [DockItem] = []
        for id in settings.pinnedBundleIDs {
            guard let url = ws.urlForApplication(withBundleIdentifier: id) else { continue }
            result.append(DockItem(id: id, name: FileManager.default.displayName(atPath: url.path)
                                    .replacingOccurrences(of: ".app", with: ""),
                                   icon: ws.icon(forFile: url.path), url: url,
                                   isRunning: runningIDs.contains(id), isPinned: true))
        }
        for app in running {
            guard let id = app.bundleIdentifier, !settings.pinnedBundleIDs.contains(id) else { continue }
            result.append(DockItem(id: id, name: app.localizedName ?? id,
                                   icon: app.icon ?? NSImage(), url: app.bundleURL,
                                   isRunning: true, isPinned: false))
        }
        frontmostID = ws.frontmostApplication?.bundleIdentifier
        if result != items { items = result }
    }

    func open(_ item: DockItem) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: item.id).first {
            if app.isActive { app.hide() } else {
                app.unhide()
                // Through NSWorkspace: activate() from a background (accessory) app is often ignored
                // by macOS, and this also reopens a window if the app has none (like the real Dock).
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = true
                if let url = item.url { NSWorkspace.shared.openApplication(at: url, configuration: cfg) }
                else { app.activate(options: [.activateAllWindows]) }
            }
        } else if let url = item.url {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    func quit(_ item: DockItem) {
        NSRunningApplication.runningApplications(withBundleIdentifier: item.id).forEach { $0.terminate() }
    }

    func reveal(_ item: DockItem) {
        if let url = item.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    /// Files dropped on an app icon are opened with that app.
    func openFiles(_ urls: [URL], with item: DockItem) {
        guard let app = item.url else { return }
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct DockView: View {
    @ObservedObject var model: DockModel
    @ObservedObject var settings: Settings
    @ViewState private var hoverX: CGFloat?
    @ViewState private var hoveredID: String?

    private var size: CGFloat { settings.iconSize }
    private let spacing: CGFloat = 12
    private let pad: CGFloat = 14
    static let appsID = "lumen-apps"

    /// Static x centres of every slot (icons keep their width and scale from the bottom, as in
    /// DockItem.qml), so the proximity maths never chases a moving layout.
    private var centers: (apps: CGFloat, items: [CGFloat], trash: CGFloat) {
        var x = pad
        let apps = x + size / 2
        x += size + spacing + 1 + spacing
        var items: [CGFloat] = []
        for (i, item) in model.items.enumerated() {
            if i > 0, !item.isPinned, model.items[i - 1].isPinned { x += 1 + spacing }
            items.append(x + size / 2)
            x += size + spacing
        }
        x += 1 + spacing
        return (apps, items, x + size / 2)
    }

    private var separator: some View {
        Rectangle().fill(Lumen.text.opacity(0.15)).frame(width: 1, height: size * 0.6)
            .padding(.bottom, 8 + size * 0.2)
    }

    var body: some View {
        let c = centers
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: spacing) {
                DockSlot(size: size, scale: scale(at: c.apps), label: "Apps", showLabel: hoveredID == Self.appsID,
                         action: { (NSApp.delegate as? AppDelegate)?.launcher?.toggle() }) {
                    AppsGridSprite(color: Lumen.text, size: size)
                }
                .onHover { hoveredID = $0 ? Self.appsID : (hoveredID == Self.appsID ? nil : hoveredID) }
                separator
                ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                    if index > 0, !item.isPinned, model.items[index - 1].isPinned { separator }
                    DockIcon(item: item, size: size, scale: scale(at: index < c.items.count ? c.items[index] : 0),
                             isFront: model.frontmostID == item.id,
                             showLabel: hoveredID == item.id, model: model, settings: settings)
                        .onHover { hoveredID = $0 ? item.id : (hoveredID == item.id ? nil : hoveredID) }
                }
                separator
                TrashIcon(trash: model.trash, size: size, scale: scale(at: c.trash),
                          showLabel: hoveredID == TrashModel.id)
                    .onHover { hoveredID = $0 ? TrashModel.id : (hoveredID == TrashModel.id ? nil : hoveredID) }
            }
            .padding(.horizontal, pad)
            .padding(.top, 8).padding(.bottom, 4)
            .background(PixelFrame(fillOpacity: 0.94))
            .onContinuousHover(coordinateSpace: .local) { phase in
                if case .active(let p) = phase { hoverX = p.x }
                else { withAnimation(.easeOut(duration: 0.18)) { hoverX = nil } }
            }
            .padding(.bottom, 6)
            .offset(y: model.revealed ? 0 : size * max(settings.magnification, 1) + 40)
            .opacity(model.revealed ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
    }

    /// DockItem.qml: scale = 1 + 0.22 * proximity, proximity falling off over iconSize * 1.8.
    /// The Settings magnification scales the effect (1.6, the default, gives Lumen's 0.22).
    private func scale(at center: CGFloat) -> CGFloat {
        guard let x = hoverX, settings.magnification > 1 else { return 1 }
        let proximity = max(0, 1 - abs(x - center) / (size * 1.8))
        return 1 + 0.22 * (settings.magnification - 1) / 0.6 * proximity
    }
}

/// One dock slot: fixed width, content scaled from the bottom, label above, indicator below.
struct DockSlot<Content: View>: View {
    let size: CGFloat
    let scale: CGFloat
    let label: String
    let showLabel: Bool
    var running = false
    var front = false
    var lift: CGFloat = 0
    var bright = false
    /// Click action. Handled by the press gesture below: a zero-distance drag gesture next to a
    /// separate onTapGesture swallowed the taps, so clicks on dock icons did nothing.
    var action: () -> Void = {}
    @ViewBuilder var content: Content
    @ViewState private var pressed = false

    var body: some View {
        VStack(spacing: 4) {
            content
                .frame(width: size, height: size)
                .overlay(Color.black.opacity(pressed ? 0.25 : 0))   // press feedback, like pushing a key
                .brightness(bright ? 0.15 : 0)
                .scaleEffect(scale, anchor: .bottom)
                .offset(y: -lift)
                .overlay(alignment: .top) {
                    if showLabel { PixelLabel(text: label).offset(y: -34 - size * (scale - 1)).transition(.opacity) }
                }
            // Running indicator: a pixel square, or a gold bar for the focused app.
            Rectangle()
                .fill(front ? Lumen.gold : Lumen.lavender.opacity(0.8))
                .frame(width: front ? 16 : 4, height: 4)
                .opacity(running ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: front)
        }
        .frame(width: size)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !pressed { pressed = true } }
            .onEnded { v in
                pressed = false
                if abs(v.translation.width) < 12, abs(v.translation.height) < 12 { action() }
            })
    }
}

struct DockIcon: View {
    let item: DockItem
    let size: CGFloat
    let scale: CGFloat
    let isFront: Bool
    let showLabel: Bool
    let model: DockModel
    @ObservedObject var settings: Settings
    @ViewState private var bounce = false
    @ViewState private var dropTarget = false

    var body: some View {
        DockSlot(size: size, scale: scale, label: item.name, showLabel: showLabel,
                 running: item.isRunning, front: isFront, lift: bounce ? 14 : 0, bright: dropTarget,
                 action: {
                     if !item.isRunning { startBounce(3) }
                     model.open(item)
                 }) {
            ChunkyIcon(image: item.icon, key: item.id, size: size)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers in
            loadURLs(providers) { model.openFiles($0, with: item) }
            return true
        }
        .contextMenu {
            Button(item.isPinned ? "Remove from Dock" : "Keep in Dock") { settings.togglePin(item.id) }
            Button("Show in Finder") { model.reveal(item) }
            if item.isRunning {
                Divider()
                Button("Quit") { model.quit(item) }
            }
        }
    }

    /// Launch bounce (DockItem.qml): up 14 px, then a bouncy landing, a few times.
    private func startBounce(_ times: Int) {
        guard times > 0 else { return }
        withAnimation(.easeOut(duration: 0.26)) { bounce = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(.spring(duration: 0.36, bounce: 0.55)) { bounce = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.48) { startBounce(times - 1) }
        }
    }
}

/// The Trash tile at the right end of the dock, like Apple's: click opens it in Finder,
/// files dropped on it are moved to the Trash, and the icon shows empty or full.
final class TrashModel: ObservableObject {
    static let id = "trash"
    @Published private(set) var isFull = false
    private let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
    private var watcher: DispatchSourceFileSystemObject?

    init() {
        refresh()
        // Watch ~/.Trash so the icon flips when anything (Finder, ⌘⌫, rm) changes it.
        // If macOS doesn't let us open the folder, refresh on app switches instead.
        let fd = Darwin.open(url.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename], queue: .main)
            src.setEventHandler { [weak self] in self?.refresh() }
            src.setCancelHandler { Darwin.close(fd) }
            src.resume()
            watcher = src
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let items = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        let full = items.contains { $0 != ".DS_Store" && $0 != ".localized" }
        if full != isFull { isFull = full }
    }

    var icon: NSImage {
        NSImage(named: isFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
    }

    func open() {
        NSWorkspace.shared.open(url)
    }

    func moveToTrash(_ urls: [URL]) {
        NSWorkspace.shared.recycle(urls) { [weak self] _, _ in DispatchQueue.main.async { self?.refresh() } }
    }

    /// Asks Finder to empty the Trash (Finder also handles locked and in-use files).
    func empty() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var err: NSDictionary?
            NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&err)
            if let err { NSLog("NotchDock: empty trash failed: \(err)") }
            DispatchQueue.main.async { self?.refresh() }
        }
    }
}

struct TrashIcon: View {
    @ObservedObject var trash: TrashModel
    let size: CGFloat
    let scale: CGFloat
    let showLabel: Bool
    @ViewState private var dropTarget = false

    var body: some View {
        DockSlot(size: size, scale: scale, label: "Trash", showLabel: showLabel, bright: dropTarget,
                 action: { trash.open() }) {
            ChunkyIcon(image: trash.icon, key: trash.isFull ? "trash-full" : "trash-empty", size: size)
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers in
            loadURLs(providers) { trash.moveToTrash($0) }
            return true
        }
        .contextMenu {
            Button("Open") { trash.open() }
            if trash.isFull {
                Divider()
                // Emptying can't be undone, so it takes a second, deliberate click.
                Menu("Empty Trash") {
                    Button("Empty Trash Now (can't be undone)", role: .destructive) { trash.empty() }
                }
            }
        }
    }
}

func loadURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
    let group = DispatchGroup()
    var urls: [URL] = []
    for p in providers {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url { DispatchQueue.main.async { urls.append(url) } }
            group.leave()
        }
    }
    group.notify(queue: .main) { completion(urls) }
}

final class DockController {
    let settings: Settings
    let model: DockModel
    private(set) var panel: FloatingPanel
    private var bag = Set<AnyCancellable>()
    private var mouseMonitors: [Any] = []
    private var triggers: [FloatingPanel] = []   // one 2 px strip per screen while hidden
    private var hidden = false
    /// The screen the dock is on. It moves to whichever screen's bottom edge the pointer hits.
    /// (Never NSScreen.main: that follows keyboard focus, so the dock and its edge strip used to
    /// end up on different monitors and the dock would not come back.)
    private var screenID: UInt32 = 0
    private var rebuildToken: Int32 = NOTIFY_TOKEN_INVALID
    private var fullScreenIDs: Set<UInt32> = []   // screens showing a full-screen app: no dock there

    func setFullScreen(_ ids: Set<UInt32>) {
        fullScreenIDs = ids
        if ids.contains(screenID), !hidden { setHidden(true) }
        if settings.showDock && settings.autoHideDock && hidden { showTriggers() }
        if !settings.autoHideDock, !ids.contains(screenID), hidden { setHidden(false) }
    }

    init(settings: Settings) {
        self.settings = settings
        model = DockModel(settings: settings)
        panel = Self.makePanel(model: model, settings: settings)
        hidden = settings.autoHideDock
        model.revealed = !hidden
        reposition()
        settings.$autoHideDock.dropFirst().sink { [weak self] on in DispatchQueue.main.async { self?.setHidden(on) } }.store(in: &bag)
        settings.$showDock.sink { [weak self] _ in DispatchQueue.main.async { self?.applyVisibility(); self?.updateTracking() } }.store(in: &bag)
        settings.$iconSize.sink { [weak self] _ in DispatchQueue.main.async { self?.reposition() } }.store(in: &bag)
        settings.$magnification.sink { [weak self] _ in DispatchQueue.main.async { self?.reposition() } }.store(in: &bag)
        updateTracking()
        // Same cure as the top bar: after sleep/wake or a yabai restart the panel can stay on
        // screen but stop taking clicks, and only a fresh window fixes that.
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.rebuildSoon() }
        }
        notify_register_dispatch("com.eric.notchdock.rebuild", &rebuildToken, .main) { [weak self] _ in self?.rebuildSoon() }
    }

    private static func makePanel(model: DockModel, settings: Settings) -> FloatingPanel {
        let p = FloatingPanel(rect: .zero, level: .statusBar, inFullScreen: false)
        p.contentView = FirstClickHostingView(rootView: DockView(model: model, settings: settings))
        return p
    }

    private var rebuildWork: DispatchWorkItem?
    private func rebuildSoon() {
        rebuildWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.panel.orderOut(nil)
            self.panel = Self.makePanel(model: self.model, settings: self.settings)
            self.triggers.forEach { $0.orderOut(nil) }; self.triggers = []
            self.reposition()
            self.updateTracking()
        }
        rebuildWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    private static func id(of s: NSScreen) -> UInt32 {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// The dock's screen; falls back to the primary screen (the one with the menu bar).
    private var screen: NSScreen? {
        NSScreen.screens.first { Self.id(of: $0) == screenID } ?? NSScreen.screens.first
    }

    private var height: CGFloat { settings.iconSize * max(settings.magnification, 1) + 70 }

    /// The window always sits at the bottom of the screen; hiding is a slide of its content
    /// (see DockView) plus ordering the window out once the slide ends.
    private func frame(on s: NSScreen, hidden _: Bool = false) -> NSRect {
        let f = s.frame
        return NSRect(x: f.minX, y: f.minY, width: f.width, height: height)
    }

    /// Watching every mouse move system-wide wakes the app ~60-120 times a second, so:
    /// - hidden: no monitor at all; a 2 px strip at the bottom edge of each screen reveals the dock
    /// - shown:  watch moves only until the pointer leaves, then hide and stop watching
    /// - auto-hide off: nothing to watch
    private func updateTracking() {
        let auto = settings.showDock && settings.autoHideDock
        if auto && hidden { showTriggers() } else { triggers.forEach { $0.orderOut(nil) } }
        let watch = auto && !hidden
        if watch, mouseMonitors.isEmpty {
            if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] _ in self?.trackMouse() }) {
                mouseMonitors.append(g)
            }
            if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] e in self?.trackMouse(); return e }) {
                mouseMonitors.append(l)
            }
        } else if !watch, !mouseMonitors.isEmpty {
            mouseMonitors.forEach(NSEvent.removeMonitor)
            mouseMonitors = []
        }
    }

    private func showTriggers() {
        let screens = NSScreen.screens
        if triggers.count != screens.count {
            triggers.forEach { $0.orderOut(nil) }
            triggers = screens.map { _ in
                let p = FloatingPanel(rect: .zero, level: .statusBar, inFullScreen: false)
                // Not fully clear: windows with alpha-0 pixels don't receive mouse events.
                p.backgroundColor = NSColor(white: 0, alpha: 0.01)
                let v = EdgeTriggerView(frame: .zero)
                v.autoresizingMask = [.width, .height]
                p.contentView = v
                return p
            }
        }
        for (p, s) in zip(triggers, screens) {
            let id = Self.id(of: s)
            if fullScreenIDs.contains(id) { p.orderOut(nil); continue }
            (p.contentView as? EdgeTriggerView)?.onEnter = { [weak self] in
                guard let self, self.hidden, self.settings.autoHideDock else { return }
                self.reveal(on: id)
            }
            let f = s.frame
            p.setFrame(NSRect(x: f.minX, y: f.minY, width: f.width, height: 2), display: false)
            p.orderFrontRegardless()
        }
    }

    /// Move the (hidden) dock to the given screen and slide it up there.
    private func reveal(on id: UInt32) {
        guard !fullScreenIDs.contains(id) else { return }
        if id != screenID, let s = NSScreen.screens.first(where: { Self.id(of: $0) == id }) {
            screenID = id
            panel.setFrame(frame(on: s, hidden: true), display: false)
        }
        setHidden(false)
    }

    /// The panel is wide and tall enough for magnified icons and labels; the
    /// transparent area lets clicks fall through to windows below.
    func reposition() {
        guard let s = screen else { return }
        screenID = Self.id(of: s)
        panel.setFrame(frame(on: s, hidden: hidden), display: true)
        applyVisibility()
        if settings.showDock && settings.autoHideDock && hidden { showTriggers() }   // follow screen changes
    }

    private func applyVisibility() {
        // A hidden dock is taken off screen entirely, so it can't peek onto a monitor
        // arranged below this one or sit there as an invisible window.
        if settings.showDock && !hidden { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    private func trackMouse() {
        guard settings.showDock, let s = screen else { return }
        let p = NSEvent.mouseLocation
        if !settings.autoHideDock {
            if hidden { setHidden(false) }
            return
        }
        let f = s.frame
        let barTop = f.minY + settings.iconSize * max(settings.magnification, 1) + 30
        let onScreen = p.x >= f.minX && p.x < f.maxX
        if hidden, onScreen, p.y <= f.minY + 2 { setHidden(false) }
        else if !hidden, p.y > barTop || !onScreen { setHidden(true) }
    }

    /// Slides with a spring the GPU draws every frame (60 Hz on this Mac). Moving the window
    /// frame instead ran on the main thread, skipped frames and stuttered.
    private func setHidden(_ h: Bool) {
        hidden = h
        guard let s = screen else { return }
        let p = panel
        if !h {
            p.setFrame(frame(on: s), display: false)
            if settings.showDock { p.orderFrontRegardless() }
            withAnimation(.spring(duration: 0.38, bounce: 0.18)) { model.revealed = true }
        } else {
            withAnimation(.smooth(duration: 0.26)) { model.revealed = false }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
                if let self, self.hidden, self.panel === p { p.orderOut(nil) }
            }
        }
        updateTracking()
    }
}

/// Invisible strip along the bottom screen edge that reports when the pointer reaches it.
final class EdgeTriggerView: NSView {
    var onEnter: () -> Void = {}
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { onEnter() }
}

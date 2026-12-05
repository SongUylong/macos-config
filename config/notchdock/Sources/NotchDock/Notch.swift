import AppKit
import Combine
import QuickLookThumbnailing
import SwiftUI
import notify

/// Files parked on the notch shelf. Persisted as bookmarks so they survive relaunches.
final class ShelfModel: ObservableObject {
    @Published var files: [URL] = [] { didSet { save() } }
    @Published var expanded = false
    @Published var dropTargeted = false
    /// Every screen has a notch shelf; only the one on this display opens (CGDirectDisplayID).
    @Published var activeDisplay: UInt32 = 0

    /// Where drops that aren't files yet (browser images, links, promised files) are saved.
    static let storeDir: URL = {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchDock/Shelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// A fresh folder per drop, so names from different drops never clash.
    static func newDropDir() -> URL {
        let d = storeDir.appendingPathComponent(UUID().uuidString.prefix(8).description, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    init() { load() }

    func add(_ urls: [URL]) {
        for u in urls where !files.contains(u) { files.append(u) }
    }
    func remove(_ url: URL) { files.removeAll { $0 == url }; cleanUp(url) }
    func clear() { let old = files; files.removeAll(); old.forEach(cleanUp) }
    /// Copies we saved ourselves are deleted when they leave the shelf; real files never are.
    private func cleanUp(_ url: URL) {
        let dir = url.deletingLastPathComponent()
        guard dir.deletingLastPathComponent().standardizedFileURL == Self.storeDir.standardizedFileURL else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    private func save() {
        let data = files.compactMap { try? $0.bookmarkData() }
        UserDefaults.standard.set(data, forKey: "shelf")
    }
    private func load() {
        let data = UserDefaults.standard.array(forKey: "shelf") as? [Data] ?? []
        files = data.compactMap { d in
            var stale = false
            guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale),
                  FileManager.default.fileExists(atPath: u.path) else { return nil }
            return u
        }
    }
}

struct NotchGeometry {
    let notchWidth: CGFloat
    let notchHeight: CGFloat
    let hasNotch: Bool

    static func of(_ screen: NSScreen) -> NotchGeometry {
        let top = screen.safeAreaInsets.top
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NotchGeometry(notchWidth: screen.frame.width - l.width - r.width,
                                 notchHeight: top, hasNotch: true)
        }
        // No notch: use a slim pill under the menu bar centre as the drop target.
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        return NotchGeometry(notchWidth: 200, notchHeight: max(menuBar, 24), hasNotch: false)
    }
}

struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var animatableData: CGFloat {
        get { bottomRadius } set { bottomRadius = newValue }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let t: CGFloat = 6   // small outward flare at the top, like the hardware notch
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - bottomRadius))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + bottomRadius, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - bottomRadius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - bottomRadius), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchView: View {
    @ObservedObject var shelf: ShelfModel
    let geo: NotchGeometry
    let displayID: UInt32

    private var open: Bool { shelf.activeDisplay == displayID && (shelf.expanded || shelf.dropTargeted) }
    private var width: CGFloat { open ? max(geo.notchWidth + 260, 520) : geo.notchWidth + 12 }
    private var height: CGFloat { open ? geo.notchHeight + 130 : geo.notchHeight }

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // Solid black open or closed, so the shelf reads as the notch growing out.
                NotchShape(bottomRadius: open ? 4 : 10)
                    .fill(Color.black)
                    .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 12, y: 4)
                if open { content.padding(.top, geo.notchHeight + 4).transition(.opacity) }
                else if !shelf.files.isEmpty { collapsedBadge }
            }
            .frame(width: width, height: height)
            // Closed: only the middle of the notch opens it (small overlay).
            // Open: hover is tracked on the shelf itself, so tiles stay draggable.
            .overlay(alignment: .top) {
                if !open {
                    Color.clear
                        .frame(width: geo.hasNotch ? geo.notchWidth * 0.6 : geo.notchWidth + 12,
                               height: geo.hasNotch ? geo.notchHeight * 0.8 : geo.notchHeight)   // no hardware notch: the whole pill
                        .contentShape(Rectangle())
                        .onHover { h in if h { withAnimation(.spring(duration: 0.42, bounce: 0.22)) { shelf.activeDisplay = displayID; shelf.expanded = true } } }
                }
            }
            .onHover { h in
                if !h, shelf.expanded, shelf.activeDisplay == displayID { withAnimation(.spring(duration: 0.42, bounce: 0.22)) { shelf.expanded = false } }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(duration: 0.42, bounce: 0.22), value: open)
        .preferredColorScheme(.dark)
    }

    private var collapsedBadge: some View {
        HStack {
            Image(systemName: "tray.full.fill").font(Lumen.font(12))
            Spacer()
            Text("\(shelf.files.count)").font(Lumen.hud(12))
        }
        .foregroundStyle(Lumen.gold)
        .padding(.horizontal, 14)
        .frame(height: geo.notchHeight)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("SHELF", systemImage: "tray.full").font(Lumen.hud(13)).foregroundStyle(Lumen.gold)
                Spacer()
                if !shelf.files.isEmpty {
                    Button("Clear") { withAnimation { shelf.clear() } }
                        .buttonStyle(.plain).font(Lumen.hud(11)).foregroundStyle(Lumen.red)
                }
            }
            if shelf.files.isEmpty {
                Rectangle()
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .foregroundStyle(shelf.dropTargeted ? Lumen.gold : Lumen.lavender.opacity(0.45))
                    .overlay(Text("Drop files, images or links here").font(Lumen.font(13)).foregroundStyle(Mocha.subtext))
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.files, id: \.self) { ShelfTile(url: $0, shelf: shelf) }
                    }
                }
            }
        }
        .foregroundStyle(Mocha.text)
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
    }
}

struct ShelfTile: View {
    let url: URL
    @ObservedObject var shelf: ShelfModel
    @ViewState private var thumb: NSImage?
    @ViewState private var hover = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: thumb ?? NSWorkspace.shared.icon(forFile: url.path))
                .resizable().aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
            Text(url.lastPathComponent)
                .font(Lumen.font(11)).lineLimit(1).truncationMode(.middle)
                .frame(width: 70)
        }
        .padding(6)
        .background(PixelBox(fill: Lumen.panelLight).opacity(hover ? 1 : 0))
        .overlay(alignment: .topTrailing) {
            if hover {
                Button { withAnimation { shelf.remove(url) } } label: {
                    Image(systemName: "xmark.circle.fill").font(Lumen.font(15))
                        .symbolRenderingMode(.palette).foregroundStyle(Mocha.base, Mocha.red)
                }.buttonStyle(.plain).offset(x: 4, y: -4)
            }
        }
        .onHover { hover = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.path, forType: .string)
            }
            Divider()
            Button("Remove from Shelf") { shelf.remove(url) }
        }
        .task {
            let req = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 104, height: 104),
                                                   scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req) {
                thumb = rep.nsImage
            }
        }
    }
}

/// What the shelf accepts: real files, files a browser promises to write on drop,
/// image data, and links/text (saved as small files so they can be dragged out again).
enum ShelfDrop {
    static let types: [NSPasteboard.PasteboardType] =
        [.fileURL, .URL, .png, .tiff, .string] + NSFilePromiseReceiver.readableDraggedTypes.map { .init($0) }

    static func accepts(_ pb: NSPasteboard) -> Bool {
        guard let have = pb.types else { return false }
        return !Set(have).isDisjoint(with: types)
    }

    /// Turns whatever was dropped into file URLs, calling back on the main queue
    /// (promised files arrive a moment after the drop).
    static func read(_ pb: NSPasteboard, into add: @escaping ([URL]) -> Void) {
        let fm = FileManager.default
        // 1. Real files (Finder, Desktop, most apps).
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            add(urls); return
        }
        // 2. File promises (browsers dragging an image or download, Mail attachments, Photos).
        if let promises = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver], !promises.isEmpty {
            let dir = ShelfModel.newDropDir()
            for r in promises {
                r.receivePromisedFiles(atDestination: dir, options: [:], operationQueue: promiseQueue) { url, err in
                    if err == nil { DispatchQueue.main.async { add([url]) } }
                }
            }
            return
        }
        let dir = ShelfModel.newDropDir()
        // 3. Image data (a browser image without a promise, screenshots from some apps).
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            let name = (pb.string(forType: .URL).flatMap { URL(string: $0)?.deletingPathExtension().lastPathComponent }).flatMap { $0.isEmpty ? nil : $0 } ?? "Image"
            let u = dir.appendingPathComponent(name + ".png")
            if (try? png.write(to: u)) != nil { add([u]); return }
        }
        // 4. A link: save a .webloc that opens it (double-click, or drop into another app).
        if let s = pb.string(forType: .URL) ?? pb.string(forType: .string), let link = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)),
           let scheme = link.scheme, ["http", "https"].contains(scheme) {
            let title = (pb.string(forType: .init("public.url-name")) ?? link.host ?? "Link")
                .replacingOccurrences(of: "/", with: "-").prefix(60)
            let u = dir.appendingPathComponent(title + ".webloc")
            let plist = try? PropertyListSerialization.data(fromPropertyList: ["URL": link.absoluteString], format: .xml, options: 0)
            if let plist, (try? plist.write(to: u)) != nil { add([u]); return }
        }
        // 5. Plain text: save it as a .txt file.
        if let text = pb.string(forType: .string), !text.isEmpty {
            let u = dir.appendingPathComponent("Text.txt")
            if (try? text.write(to: u, atomically: true, encoding: .utf8)) != nil { add([u]); return }
        }
        try? fm.removeItem(at: dir)
    }
    private static let promiseQueue: OperationQueue = { let q = OperationQueue(); q.qualityOfService = .userInitiated; return q }()
}

/// AppKit drop target for the whole notch panel. SwiftUI's onDrop was unreliable in a
/// non-activating panel, so drops are handled here directly.
/// A plain NSView (not NSHostingView, which re-registers its own drag types on every
/// SwiftUI update and so drops ours) that hosts the SwiftUI shelf as a subview.
final class NotchDropView: NSView {
    let shelf: ShelfModel
    let displayID: UInt32
    var activeRect: () -> NSRect = { .zero }   // bottom-left origin; drops outside it are refused

    init(shelf: ShelfModel, geo: NotchGeometry, displayID: UInt32) {
        self.shelf = shelf
        self.displayID = displayID
        super.init(frame: .zero)
        let host = NSHostingView(rootView: NotchView(shelf: shelf, geo: geo, displayID: displayID))
        host.translatesAutoresizingMaskIntoConstraints = false
        addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: leadingAnchor), host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.topAnchor.constraint(equalTo: topAnchor), host.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        registerForDraggedTypes(ShelfDrop.types)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func update(_ info: NSDraggingInfo) -> NSDragOperation {
        var pt = convert(info.draggingLocation, from: nil)
        if isFlipped { pt.y = bounds.height - pt.y }   // activeRect uses bottom-left origin
        let inside = ShelfDrop.accepts(info.draggingPasteboard) && activeRect().contains(pt)
        if inside, shelf.activeDisplay != displayID { shelf.activeDisplay = displayID }
        if shelf.dropTargeted != inside {
            withAnimation(.spring(duration: 0.42, bounce: 0.22)) { shelf.dropTargeted = inside }
        }
        return inside ? .copy : []
    }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { update(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation { update(info) }
    override func draggingExited(_ info: NSDraggingInfo?) {
        withAnimation(.spring(duration: 0.42, bounce: 0.22)) { shelf.dropTargeted = false }
    }
    override func prepareForDragOperation(_ info: NSDraggingInfo) -> Bool { shelf.dropTargeted }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool {
        ShelfDrop.read(info.draggingPasteboard) { [weak shelf] urls in shelf?.add(urls) }
        return true
    }
    override func concludeDragOperation(_ info: NSDraggingInfo?) {
        withAnimation(.spring(duration: 0.42, bounce: 0.22)) {
            shelf.activeDisplay = displayID; shelf.dropTargeted = false; shelf.expanded = true
        }
    }
}

final class NotchController {
    let settings: Settings
    let shelf = ShelfModel()
    private var panels: [UInt32: FloatingPanel] = [:]   // one shelf per screen
    private var bag = Set<AnyCancellable>()
    private var dragMonitor: Any?
    private var dragCount = -1
    private var dragAccepted = false
    private var rebuildToken: Int32 = NOTIFY_TOKEN_INVALID

    /// Above the top bar (mainMenu + 1): the bar is rebuilt after wake and used to end up in
    /// front of the shelf, so drags over the notch landed on the bar and were refused.
    /// (Not .screenSaver: macOS never delivers drags to windows at that level.)
    static let level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)

    init(settings: Settings) {
        self.settings = settings
        settings.$showNotchShelf.sink { [weak self] _ in DispatchQueue.main.async { self?.reposition() } }.store(in: &bag)
        // While something droppable is dragged anywhere (Finder, a browser…), open the shelf
        // on that screen as the pointer nears the notch, so the target is big.
        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] e in
            self?.trackDrag(e)
        }
        // Drags that start inside NotchDock (e.g. a file from the launcher) aren't seen by the
        // global monitor, so poll the pointer until the mouse button is released.
        NotificationCenter.default.addObserver(forName: .notchdockInternalDrag, object: nil, queue: .main) { [weak self] _ in
            self?.pollInternalDrag()
        }
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.rebuildSoon() }
        }
        notify_register_dispatch("com.eric.notchdock.rebuild", &rebuildToken, .main) { [weak self] _ in self?.rebuildSoon() }
    }

    private var rebuildWork: DispatchWorkItem?
    private func rebuildSoon() {
        rebuildWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.reposition() }
        rebuildWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7, execute: w)   // after the top bar rebuilds
    }

    private static func id(of s: NSScreen) -> UInt32 {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
    private func screenUnderPointer() -> NSScreen? {
        let m = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) }
    }
    private var activePanel: FloatingPanel? { panels[shelf.activeDisplay] }

    private var pollTimer: Timer?
    private func pollInternalDrag() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if NSEvent.pressedMouseButtons & 1 == 0 {
                t.invalidate()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if self.shelf.expanded, !(self.activePanel?.frame.contains(NSEvent.mouseLocation) ?? false) { self.setExpanded(false) }
                }
                return
            }
            self.follow(pointerOnly: true)
        }
    }

    private func trackDrag(_ e: NSEvent) {
        guard !panels.isEmpty else { return }
        if e.type == .leftMouseUp {
            // Give a drop that just landed time to open the shelf before deciding to close it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.shelf.expanded, !self.shelf.dropTargeted,
                      !(self.activePanel?.frame.contains(NSEvent.mouseLocation) ?? false) else { return }
                self.setExpanded(false)
            }
            return
        }
        follow(pointerOnly: false)
    }

    /// Open the shelf on the screen under the pointer when it is near that screen's notch,
    /// close it when it leaves.
    private func follow(pointerOnly: Bool) {
        guard let screen = screenUnderPointer() else { return }
        let id = Self.id(of: screen)
        let onActive = id == shelf.activeDisplay
        // Cheap geometry first: most drags (windows, text selection) never come near the notch.
        let near = dragZone(screen, open: onActive && shelf.expanded).contains(NSEvent.mouseLocation)
        if near == (onActive && shelf.expanded) { return }
        if near && !pointerOnly {
            // Reading the drag pasteboard is IPC, so ask once per drag, not on every event.
            let pb = NSPasteboard(name: .drag)
            if pb.changeCount != dragCount { dragCount = pb.changeCount; dragAccepted = ShelfDrop.accepts(pb) }
            guard dragAccepted else { return }
        }
        if near { shelf.activeDisplay = id }
        setExpanded(near)
    }

    /// Where a drag keeps the shelf open, in screen coordinates. Closed: a generous area around
    /// the notch, so it's easy to hit. Open: the whole open shelf plus a margin, so moving down
    /// onto the drop area doesn't collapse it.
    private func dragZone(_ screen: NSScreen, open: Bool) -> NSRect {
        let geo = NotchGeometry.of(screen), f = screen.frame
        let w: CGFloat, h: CGFloat
        if open {
            w = max(geo.notchWidth + 260, 520) + 80
            h = geo.notchHeight + 130 + 50
        } else {
            w = geo.notchWidth + 160
            h = geo.notchHeight + 40
        }
        return NSRect(x: f.midX - w / 2, y: f.maxY - h, width: w, height: h)
    }

    private func setExpanded(_ v: Bool) {
        withAnimation(.spring(duration: 0.42, bounce: 0.22)) { shelf.expanded = v }
    }

    func reposition() {
        panels.values.forEach { $0.orderOut(nil) }
        panels = [:]
        guard settings.showNotchShelf else { return }
        for screen in NSScreen.screens {
            let id = Self.id(of: screen)
            let geo = NotchGeometry.of(screen)
            let w: CGFloat = 640, h: CGFloat = geo.notchHeight + 190
            let rect = NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
            let p = FloatingPanel(rect: rect, level: Self.level)
            let view = NotchDropView(shelf: shelf, geo: geo, displayID: id)
            // Accept drops on the notch itself, or on the whole shelf once it is open.
            view.activeRect = { [weak shelf] in
                let open = shelf.map { $0.activeDisplay == id && ($0.expanded || $0.dropTargeted) } ?? false
                let ww: CGFloat = open ? max(geo.notchWidth + 260, 520) + 40 : geo.notchWidth + 160
                let hh: CGFloat = open ? geo.notchHeight + 150 : geo.notchHeight + 40
                return NSRect(x: (w - ww) / 2, y: h - hh, width: ww, height: hh)
            }
            p.contentView = view
            p.orderFrontRegardless()
            panels[id] = p
        }
        if panels[shelf.activeDisplay] == nil { shelf.activeDisplay = panels.keys.first ?? 0 }
    }
}

extension Notification.Name {
    static let notchdockInternalDrag = Notification.Name("notchdockInternalDrag")
}

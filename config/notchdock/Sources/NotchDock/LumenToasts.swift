import AppKit
import ApplicationServices
import Combine
import SwiftUI

// Lumen notification toasts, top right under the bar (ported from lumen/plasma/topbar/contents/ui/Toasts.qml).
//
// macOS has no API to read other apps' notifications, so this watches the system banners with
// Accessibility: an AXObserver on Notification Center (com.apple.notificationcenterui) fires when
// a banner appears, the banner's AX subtree gives app / title / subtitle / body, and a Lumen toast
// is drawn instead. The banner's window is moved off-screen while toasts show (it is recreated for
// the next banner), so the notification still lands in Notification Center's history untouched.
// Event-driven only: no timers or polling while nothing is on screen.

/// One toast. `fraction` drives the draining timer bar (1 = full, 0 = expired).
final class ToastItem: ObservableObject, Identifiable {
    struct Action: Identifiable { let id: String; let label: String }   // id = the full AX action name
    let id: String
    let app: String, title: String, subtitle: String, body: String
    let icon: NSImage
    /// A persistent system alert (stays until answered): red outline, no timer.
    let critical: Bool
    let actions: [Action]
    let closeAction: String?
    let element: AXUIElement
    let timeout: TimeInterval
    @Published var fraction: Double = 1
    var deadline = Date.distantFuture
    var expiry: DispatchWorkItem?

    init(id: String, app: String, title: String, subtitle: String, body: String, icon: NSImage, critical: Bool,
         actions: [Action], closeAction: String?, element: AXUIElement) {
        self.id = id; self.app = app; self.title = title; self.subtitle = subtitle; self.body = body
        self.icon = icon; self.critical = critical; self.actions = actions; self.closeAction = closeAction
        self.element = element
        timeout = critical ? 0 : 6
    }
}

final class ToastModel: ObservableObject {
    @Published var items: [ToastItem] = []
}

final class ToastController {
    static let toastWidth: CGFloat = 420
    private static let edge: CGFloat = 24            // gap to the screen's right edge
    private static let ncBundleID = "com.apple.notificationcenterui"
    private static let bannerSubroles: Set<String> = ["AXNotificationCenterBanner", "AXNotificationCenterAlert"]

    private let settings: Settings
    private let model = ToastModel()
    private var panel: FloatingPanel?
    private var hosting: FirstClickHostingView<ToastStack>?
    private var observer: AXObserver?
    private var ncApp: AXUIElement?
    private var scanQueued = false
    private var seen = Set<String>()
    private var movedWindow: (element: AXUIElement, origin: CGPoint)?
    private var iconCache: [String: NSImage] = [:]
    private var sinks = Set<AnyCancellable>()

    private var enabled: Bool { UserDefaults.standard.bool(forKey: "showToasts") }
    private var dnd: Bool { (NSApp.delegate as? AppDelegate)?.topBar?.data.dnd ?? false }

    init(settings: Settings) {
        self.settings = settings
        UserDefaults.standard.register(defaults: ["showToasts": true])
        attach()
        // Notification Center restarts now and then (and after a crash): watch the new process.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == Self.ncBundleID { self?.attach() }
        }
        // Focus hides the toasts, like Lumen's FOCUS toggle (macOS shows no banners then anyway).
        (NSApp.delegate as? AppDelegate)?.topBar?.data.$dnd.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] on in if on { self?.dismissAll() } }.store(in: &sinks)
    }

    func reposition() { layout() }

    // MARK: Watching Notification Center

    private func attach() {
        if let o = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode) }
        observer = nil; ncApp = nil; movedWindow = nil
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.ncBundleID).first else { return }
        let ax = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(ax, 1.0)
        var o: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<ToastController>.fromOpaque(refcon).takeUnretainedValue().queueScan()
        }
        guard AXObserverCreate(app.processIdentifier, callback, &o) == .success, let o else { return }
        let me = Unmanaged.passUnretained(self).toOpaque()
        for n in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification, kAXUIElementDestroyedNotification] {
            AXObserverAddNotification(o, ax, n as CFString, me)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode)
        observer = o; ncApp = ax
    }

    /// Several AX events arrive per banner; one scan handles them all.
    private func queueScan() {
        guard !scanQueued else { return }
        scanQueued = true
        DispatchQueue.main.async { [weak self] in self?.scanQueued = false; self?.scan() }
    }

    private func scan() {
        guard let ncApp else { return }
        let window = (Self.attr(ncApp, kAXWindowsAttribute) as? [AXUIElement] ?? [])
            .first { (Self.attr($0, kAXSubroleAttribute) as? String) == "AXSystemDialog" }
        guard let window else {                       // no banner window: system alerts are gone too
            movedWindow = nil
            for item in model.items where item.critical { remove(item) }
            return
        }
        // The same window is Notification Center's side panel when the user opens it. Banners on
        // their own are just banner groups inside the scroll area; headings, buttons, text or
        // widgets mean the panel is open, and then nothing is toasted or moved.
        var banners: [AXUIElement] = [], panelOpen = false
        func walk(_ e: AXUIElement, _ depth: Int) {
            let role = Self.attr(e, kAXRoleAttribute) as? String ?? ""
            if Self.bannerSubroles.contains(Self.attr(e, kAXSubroleAttribute) as? String ?? "") { banners.append(e); return }
            if role == "AXScrollBar" { return }
            guard ["AXWindow", "AXGroup", "AXScrollArea"].contains(role), depth < 8 else { panelOpen = true; return }
            let kids = Self.attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? []
            let id = Self.attr(e, kAXIdentifierAttribute) as? String ?? ""
            if id.hasPrefix("widget"), !kids.isEmpty { panelOpen = true; return }
            for k in kids { walk(k, depth + 1) }
        }
        walk(window, 0)
        let found = banners.map { (id: Self.attr($0, kAXIdentifierAttribute) as? String ?? Self.attr($0, kAXDescriptionAttribute) as? String ?? "", element: $0) }
        let present = Set(found.map(\.id))
        let fresh = found.filter { !$0.id.isEmpty && !seen.contains($0.id) }
        if seen.count > 400 { seen = present }
        seen.formUnion(present)
        for item in model.items where item.critical && !present.contains(item.id) { remove(item) }

        if panelOpen || fresh.count > 3 || !enabled || dnd { restoreWindow(); return }
        for b in fresh { if let item = makeItem(id: b.id, element: b.element) { show(item) } }
        if model.items.isEmpty || present.isEmpty { restoreWindow() } else { hideWindow(window) }
    }

    private func makeItem(id: String, element: AXUIElement) -> ToastItem? {
        var parts: [String: String] = [:]
        for k in Self.attr(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
            guard let key = Self.attr(k, kAXIdentifierAttribute) as? String, let v = Self.attr(k, kAXValueAttribute) as? String else { continue }
            parts[key] = v
        }
        let desc = Self.attr(element, kAXDescriptionAttribute) as? String ?? ""
        let title = parts["title"] ?? "", subtitle = parts["subtitle"] ?? ""
        var body = parts["body"] ?? ""
        // The description reads "App, title, subtitle, body": the app name is what precedes the title.
        var app = desc
        if let first = [title, subtitle, body].first(where: { !$0.isEmpty }), let r = desc.range(of: ", " + first) {
            app = String(desc[..<r.lowerBound])
        } else if let r = desc.range(of: ", ") {
            app = String(desc[..<r.lowerBound])
            if title.isEmpty && body.isEmpty { body = String(desc[r.upperBound...]) }
        }
        if title.isEmpty && subtitle.isEmpty && body.isEmpty && app.isEmpty { return nil }

        var names: CFArray?
        AXUIElementCopyActionNames(element, &names)
        var actions: [ToastItem.Action] = [], close: String?
        for name in names as? [String] ?? [] where name.hasPrefix("Name:") {
            let label = String(name.dropFirst(5).prefix { $0 != "\n" })
            if label == "Close" { close = name }
            // "Show" is the banner's default action (a click on the toast); "Reply" needs the banner's text field.
            else if !["Show", "Show Details", "Clear", "Clear All", "Reply"].contains(label), actions.count < 3 {
                actions.append(.init(id: name, label: label))
            }
        }
        let critical = (Self.attr(element, kAXSubroleAttribute) as? String) == "AXNotificationCenterAlert"
        return ToastItem(id: id, app: app, title: title, subtitle: subtitle, body: body, icon: icon(for: app),
                         critical: critical, actions: actions, closeAction: close, element: element)
    }

    // MARK: The system banner window

    /// Park the banner window beyond every screen so only the Lumen toast shows. The window is
    /// destroyed when its banners leave and recreated in place for the next one.
    private func hideWindow(_ window: AXUIElement) {
        if let m = movedWindow, CFEqual(m.element, window) { return }
        var origin = CGPoint.zero
        if let v = Self.attr(window, kAXPositionAttribute) { AXValueGetValue(v as! AXValue, .cgPoint, &origin) }
        let right = NSScreen.screens.map(\.frame.maxX).max() ?? 4000
        var p = CGPoint(x: right + 200, y: origin.y)
        guard let v = AXValueCreate(.cgPoint, &p),
              AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, v) == .success else { return }
        movedWindow = (window, origin)
    }

    private func restoreWindow() {
        guard let moved = movedWindow else { return }
        movedWindow = nil
        var p = moved.origin
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(moved.element, kAXPositionAttribute as CFString, v) }
    }

    // MARK: Toasts

    private func show(_ item: ToastItem) {
        model.items.insert(item, at: 0)
        while model.items.count > 4, let last = model.items.last(where: { !$0.critical }) ?? model.items.last { remove(last, relayout: false) }
        layoutSoon()
    }

    /// The toast is on screen: start its countdown (an animation started before the view exists would not show).
    func appeared(_ item: ToastItem) {
        guard item.timeout > 0, item.expiry == nil, item.fraction == 1 else { return }
        item.deadline = Date().addingTimeInterval(item.timeout)
        run(item)
    }

    /// Start (or resume) the countdown from the item's deadline.
    private func run(_ item: ToastItem) {
        let left = max(0.05, item.deadline.timeIntervalSinceNow)
        item.expiry?.cancel()
        let work = DispatchWorkItem { [weak self, weak item] in if let item { self?.remove(item) } }
        item.expiry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + left, execute: work)
        withAnimation(.linear(duration: left)) { item.fraction = 0 }
    }

    /// The timer waits while the pointer is over the toast.
    func hover(_ item: ToastItem, _ inside: Bool) {
        guard item.timeout > 0, model.items.contains(where: { $0 === item }) else { return }
        if inside {
            let left = max(0.3, item.deadline.timeIntervalSinceNow)
            item.expiry?.cancel(); item.expiry = nil
            item.deadline = .distantFuture
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { item.fraction = left / item.timeout }
        } else if item.expiry == nil {
            item.deadline = Date().addingTimeInterval(item.fraction * item.timeout)
            run(item)
        }
    }

    /// Click on the toast: the banner's default action while the banner still exists, otherwise
    /// bring the app forward if it is running.
    func activate(_ item: ToastItem) {
        if AXUIElementPerformAction(item.element, kAXPressAction as CFString) != .success {
            NSWorkspace.shared.runningApplications.first { $0.localizedName == item.app }?.activate()
        }
        remove(item)
    }

    func perform(_ action: ToastItem.Action, on item: ToastItem) {
        AXUIElementPerformAction(item.element, action.id as CFString)
        remove(item)
    }

    /// The x: banners just lose their toast (history stays); a persistent alert is closed for real,
    /// as its own Close button would, since it would otherwise wait off-screen forever.
    func close(_ item: ToastItem) {
        if item.critical, let c = item.closeAction { AXUIElementPerformAction(item.element, c as CFString) }
        remove(item)
    }

    private func remove(_ item: ToastItem, relayout: Bool = true) {
        item.expiry?.cancel(); item.expiry = nil
        model.items.removeAll { $0 === item }
        if relayout { layoutSoon() }
    }

    private func dismissAll() {
        for item in model.items { item.expiry?.cancel() }
        model.items.removeAll()
        restoreWindow()
        layoutSoon()
    }

    // MARK: Panel

    private func layoutSoon() { DispatchQueue.main.async { [weak self] in self?.layout() } }

    private func layout() {
        guard !model.items.isEmpty, let screen = NSScreen.screens.first else { panel?.orderOut(nil); return }
        if panel == nil {
            let p = FloatingPanel(rect: .zero, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2))
            let h = FirstClickHostingView(rootView: ToastStack(model: model, controller: self))
            p.contentView = h
            panel = p; hosting = h
        }
        guard let panel, let hosting else { return }
        let width = Self.toastWidth + 8 + Self.edge
        // The panel's hosting view has no sizing constraints (FirstClickHostingView), so measure with a throwaway one.
        let measure = NSHostingController(rootView: ToastStack(model: model, controller: self))
        let height = max(1, ceil(measure.sizeThatFits(in: CGSize(width: width, height: 4000)).height))
        let f = screen.frame
        panel.setFrame(NSRect(x: f.maxX - width, y: f.maxY - 56 - height, width: width, height: height), display: true)
        panel.orderFrontRegardless()
    }

    // MARK: Helpers

    private static func attr(_ e: AXUIElement, _ name: String) -> Any? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    /// The banner only names the app, so the icon is looked up by name: running apps first, then the usual folders.
    private func icon(for app: String) -> NSImage {
        if let hit = iconCache[app] { return hit }
        var image = NSWorkspace.shared.runningApplications.first { $0.localizedName == app }?.icon
        if image == nil, !app.isEmpty {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let dirs = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities",
                        home + "/Applications", "/System/Library/CoreServices", "/System/Library/CoreServices/Applications"]
            if let path = dirs.map({ "\($0)/\(app).app" }).first(where: { FileManager.default.fileExists(atPath: $0) }) {
                image = NSWorkspace.shared.icon(forFile: path)
            }
        }
        let result = image ?? NSImage(systemSymbolName: "bell.fill", accessibilityDescription: nil) ?? NSImage()
        iconCache[app] = result
        return result
    }
}

// MARK: Views

struct ToastStack: View {
    @ObservedObject var model: ToastModel
    let controller: ToastController
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.items) { ToastView(item: $0, controller: controller) }
        }
        .padding(4)
        .frame(width: ToastController.toastWidth + 32, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ToastView: View {
    @ObservedObject var item: ToastItem
    let controller: ToastController
    @ViewState private var shown = false
    @ViewState private var hover = false
    @ViewState private var closeHover = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: item.icon).resizable().interpolation(.high).frame(width: 40, height: 40)
                .frame(width: 56, height: 56)
                .background(PixelBox(fill: Lumen.panelLight))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text((item.app.isEmpty ? "Notification" : item.app).uppercased())
                        .font(Lumen.hud(11)).foregroundStyle(Lumen.lavender).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("x").font(Lumen.hud(14)).foregroundStyle(closeHover ? Lumen.gold : Lumen.textDim)
                        .frame(width: 20, height: 16).contentShape(Rectangle())
                        .onHover { closeHover = $0 }
                        .onTapGesture { controller.close(item) }
                }
                if !item.title.isEmpty {
                    Text(item.title).font(Lumen.font(16, bold: true)).foregroundStyle(Lumen.text).lineLimit(2)
                }
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(Lumen.font(14)).foregroundStyle(Lumen.text).lineLimit(1)
                }
                if !item.body.isEmpty {
                    Text(item.body).font(Lumen.font(14)).foregroundStyle(Lumen.textDim).lineLimit(4)
                }
                if !item.actions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(item.actions) { ToastActionButton(label: $0.label) { [a = $0] in controller.perform(a, on: item) } }
                    }
                    .padding(.top, 4)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 18).padding(.trailing, 14).padding(.top, 12).padding(.bottom, 16)
        .frame(width: ToastController.toastWidth, alignment: .leading)
        .background(PixelBox(outline: item.critical ? Lumen.red : (hover ? Lumen.gold : Lumen.ink), fill: Lumen.panel))
        .overlay(alignment: .leading) {       // accent stripe
            Rectangle().fill(item.critical ? Lumen.red : Lumen.gold).frame(width: 4).padding(.vertical, 6).padding(.leading, 4)
        }
        .overlay(alignment: .bottomLeading) { // draining timer bar
            if item.timeout > 0 {
                Rectangle().fill(Lumen.gold.opacity(0.8))
                    .frame(width: ToastController.toastWidth - 16, height: 2)
                    .scaleEffect(x: item.fraction, y: 1, anchor: .leading)
                    .padding(.leading, 8).padding(.bottom, 4)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { controller.activate(item) }
        .onHover { hover = $0; controller.hover(item, $0) }
        .offset(x: shown ? 0 : ToastController.toastWidth + 32)   // slide in from the right
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(.spring(duration: 0.26, bounce: 0.2)) { shown = true }
            controller.appeared(item)
        }
    }
}

struct ToastActionButton: View {
    let label: String
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Text(label).font(Lumen.font(13, bold: true)).foregroundStyle(hover ? Lumen.ink : Lumen.text).lineLimit(1)
            .padding(.horizontal, 11).frame(height: 26)
            .background(PixelBox(fill: hover ? Lumen.gold : Lumen.violet, bevel: false))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
    }
}

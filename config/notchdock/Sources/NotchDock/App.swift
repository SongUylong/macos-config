import AppKit
import Combine
import ApplicationServices
import SwiftUI

@main
struct NotchDockApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = Settings.shared
    var dock: DockController?
    var notch: NotchController?
    var topBar: TopBarController?
    var launcher: LauncherController?
    var switcher: SwitcherController?
    var wallpaper: WallpaperController?   // Lumen Pixel World live wallpaper
    var toasts: ToastController?          // Lumen notification toasts (LumenToasts.swift)
    var fullScreenSink: AnyCancellable?
    var keyboardGuard: KeyboardGuard?
    var settingsWindow: NSWindow?
    var statusItem: NSStatusItem?
    var volumeHUD: VolumeHUDController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessibility calls into a hung app wait 6 s each by default. Menus and the bar make
        // many of them on the main thread, so one beach-balling app froze the bar and (through
        // the Cmd+Tab event tap) every keystroke. Cap every AX call at 1 s instead.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1.0)
        wallpaper = WallpaperController(settings: settings)
        dock = DockController(settings: settings)
        topBar = TopBarController(settings: settings)
        toasts = ToastController(settings: settings)
        // The dock gets out of the way of full-screen apps too (yabai tells the bar which screens).
        fullScreenSink = topBar?.data.$spaces
            .map { Set($0.filter { $0.visible && $0.fullscreen }.map(\.display)) }
            .removeDuplicates()
            .sink { [weak self] ids in DispatchQueue.main.async { self?.dock?.setFullScreen(ids) } }
        notch = NotchController(settings: settings)
        keyboardGuard = KeyboardGuard(settings: settings)
        launcher = LauncherController()
        switcher = SwitcherController()
        volumeHUD = VolumeHUDController()
        setupStatusItem()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func screensChanged() {
        dock?.reposition()
        topBar?.reposition()
        notch?.reposition()
        wallpaper?.reposition()
        toasts?.reposition()
    }

    func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "NotchDock")
        let menu = NSMenu()
        menu.addItem(withTitle: "Open Launcher", action: #selector(openLauncher), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit NotchDock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc func openLauncher() { launcher?.show() }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 460),
                             styleMask: [.titled, .closable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(settings: settings))
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}

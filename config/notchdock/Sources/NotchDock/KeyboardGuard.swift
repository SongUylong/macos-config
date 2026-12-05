import Combine
import Foundation
import IOKit.hid

/// Settings > Keyboard > "Turn off the built-in keyboard while an external one is connected".
///
/// How: while an external USB/Bluetooth keyboard is connected, every key of the built-in
/// keyboard is remapped to "nothing" with hidutil (macOS's own key remapping, applied only to
/// the built-in keyboard). When it disconnects, keymap.sh puts the normal remaps back.
/// Grabbing the device ("seize") doesn't work on Apple Silicon: the built-in keyboard's key
/// presses reach macOS through a path that skips the part a seize holds.
/// The trackpad is a separate device and keeps working; the media keys on the top row too.
/// Cost: nothing at rest. macOS calls us only when a keyboard connects or disconnects.
final class KeyboardGuard {
    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var external: Set<IOHIDDevice> = []
    private var off = false
    private var bag = Set<AnyCancellable>()
    private let settings: Settings
    private static let builtIn = #"{"Product":"Apple Internal Keyboard / Trackpad","PrimaryUsagePage":1,"PrimaryUsage":6}"#
    private static let keymap = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("dotfiles/config/keymap/keymap.sh").path

    init(settings: Settings) {
        self.settings = settings
        // Keyboards only (Generic Desktop / Keyboard); trackpads and mice are never touched.
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                                                kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            Unmanaged<KeyboardGuard>.fromOpaque(ctx!).takeUnretainedValue().added(device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            Unmanaged<KeyboardGuard>.fromOpaque(ctx!).takeUnretainedValue().removed(device)
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let r = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if r != kIOReturnSuccess { klog("keyboard watcher could not start (error \(String(r, radix: 16)))") }
        settings.$disableBuiltInKeyboard.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.apply() }
        }.store(in: &bag)
        // keymap.sh runs at login too and would bring the keys back; apply once more after it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.apply(force: true) }
    }

    deinit { if off { Self.run(Self.keymap, []) } }

    private func prop(_ d: IOHIDDevice, _ key: String) -> Any? { IOHIDDeviceGetProperty(d, key as CFString) }

    private func added(_ d: IOHIDDevice) {
        let name = prop(d, kIOHIDProductKey) as? String ?? ""
        let transport = prop(d, kIOHIDTransportKey) as? String ?? ""
        let isBuiltIn = (prop(d, "Built-In") as? Bool) == true || name.contains("Apple Internal")
        if isBuiltIn {
            // The built-in keyboard came back (e.g. after sleep) without our mapping.
            apply(force: true)
        } else if ["USB", "Bluetooth", "Bluetooth Low Energy"].contains(transport), !name.contains("Karabiner") {
            // Real external keyboards only: virtual keyboards (remappers, the keyboard
            // backlight, Universal Control) don't count.
            external.insert(d)
            klog("external keyboard connected: \(name) (\(transport))")
            apply()
        }
    }

    private func removed(_ d: IOHIDDevice) {
        guard external.remove(d) != nil else { return }
        klog("external keyboard disconnected: \(prop(d, kIOHIDProductKey) as? String ?? "?")")
        apply()
    }

    /// Built-in keys dead while an external keyboard is present; normal otherwise.
    private func apply(force: Bool = false) {
        let want = settings.disableBuiltInKeyboard && !external.isEmpty
        guard want != off || force else { return }
        off = want
        DispatchQueue.global(qos: .utility).async {
            if want {
                // Every key (usage 0x04-0xE7) and fn -> "no key".
                let none = 0x7_0000_0000
                let maps = (0x04...0xE7).map { (0x7_0000_0000 + $0, none) } + [(0xFF_0000_0003, none)]
                let json = "{\"UserKeyMapping\":[" + maps.map {
                    "{\"HIDKeyboardModifierMappingSrc\":\($0.0),\"HIDKeyboardModifierMappingDst\":\($0.1)}"
                }.joined(separator: ",") + "]}"
                Self.run("/usr/bin/hidutil", ["property", "--matching", Self.builtIn, "--set", json])
                klog("built-in keyboard off")
            } else {
                Self.run(Self.keymap, [])
                klog("built-in keyboard on")
            }
        }
    }

    private static func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run(); p.waitUntilExit()
    }
}

/// Appends a line to ~/.cache/notchdock/keyboard.log.
func klog(_ msg: String) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/notchdock/keyboard.log")
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let line = "\(Date()) \(msg)\n"
    if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
    else { try? line.write(to: url, atomically: true, encoding: .utf8) }
}

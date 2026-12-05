import AppKit
import AudioToolbox
import Combine
import CoreAudio
import Darwin
import IOKit.ps
import Network
import notify

// Catppuccin Mocha, same palette as the old SketchyBar config.
enum Mocha {
    // Legacy names, now mapped onto the Lumen Pixel palette (see Lumen.swift) so every surface is recoloured.
    static let crust = Color(hex: 0x0d0821)
    static let base = Color(hex: 0x140d2b), surface0 = Color(hex: 0x2d2257), surface1 = Color(hex: 0x3a2f66)
    static let overlay0 = Color(hex: 0x6b5aa8), text = Color(hex: 0xf4efff), subtext = Color(hex: 0xcbbfff)
    static let mauve = Color(hex: 0xb9a6ff), red = Color(hex: 0xff5d73), peach = Color(hex: 0xffc857)
    static let yellow = Color(hex: 0xffe08f), green = Color(hex: 0x7cf29a), teal = Color(hex: 0x5ee6ff)
    static let blue = Color(hex: 0x8b7cff), lavender = Color(hex: 0xb9a6ff)
}

import SwiftUI
extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// Runs a shell command and returns trimmed stdout.
@discardableResult
func sh(_ cmd: String, env: [String: String] = [:]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-c", cmd]
    var e = ProcessInfo.processInfo.environment
    e["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:" + (e["PATH"] ?? "")
    e.merge(env) { $1 }
    p.environment = e
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
}

let yabaiPath = FileManager.default.isExecutableFile(atPath: "/usr/local/bin/yabai") ? "/usr/local/bin/yabai" : "/opt/homebrew/bin/yabai"

/// Runs a program directly (no shell) and returns its raw stdout. Cheaper than `sh` for hot paths.
func run(_ exe: String, _ args: [String]) -> Data {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    let out = Pipe()
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return Data() }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return data
}

func bg(_ work: @escaping () -> Void) { DispatchQueue.global(qos: .utility).async(execute: work) }
func main(_ work: @escaping () -> Void) { DispatchQueue.main.async(execute: work) }

struct SpaceInfo: Identifiable, Equatable {
    let id: Int
    var focused: Bool
    var visible = false            // shown on its display (each display shows one space)
    var display: UInt32 = 0        // CGDirectDisplayID of the display it lives on
    var fullscreen = false         // a native full-screen app's own desktop
    var apps: [String]   // app names, front-most first
}

struct UsageMeter: Equatable { var pct: Double?; var reset: Date? }
struct AIAccount: Identifiable, Equatable {
    let id: String
    var title: String
    var fiveHour = UsageMeter()
    var weekly = UsageMeter()
    var extra: [String] = []
    var updated: Date? = nil   // when these numbers were read
    var live = false           // read from a running Claude Code (exact), not the polled API
}

struct MediaInfo: Equatable { var title: String; var artist: String; var bundle: String; var playing: Bool }

/// All live data for the top bar.
///
/// Battery life matters more than freshness here, so almost everything is event-driven:
/// - spaces: NSWorkspace notifications + a Darwin notification yabai posts on window events
/// - battery / charging: IOPowerSources notifications (no `pmset` process)
/// - volume / mute: CoreAudio property listeners (no `osascript`)
/// - Wi-Fi up/down: NWPathMonitor
/// - clock: one timer aligned to the minute
/// - CPU / RAM / temp / power draw: only sampled while the stats dropdown is open
/// The remaining timers are slow safety nets with generous tolerance so macOS can coalesce wake-ups.
final class BarData: ObservableObject {
    @Published var spaces: [SpaceInfo] = []
    @Published var frontApp = ""
    @Published var now = Date()
    @Published var batteryPct = 0
    @Published var charging = false
    @Published var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @Published var caffeinated = false
    @Published var cpu = 0
    @Published var ram = 0
    @Published var temp = "--"
    @Published var diskFree = "--"
    @Published var charger = "--"
    @Published var powerDraw = "--"
    @Published var volume = 0
    @Published var muted = false
    @Published var mic = 0
    /// Display and keyboard backlight, 0-100; nil when this Mac has no such control. Read when the control centre opens.
    @Published var brightness: Int?
    @Published var keyLight: Int?
    @Published var wifi = ""
    @Published var ip = ""
    @Published var btDevices: [String] = []
    @Published var media: MediaInfo?
    @Published var ai: [AIAccount] = []
    @Published var aiUpdated: Date?

    private var timers: [Timer] = []
    private var clockTimer: Timer?
    private var aiTimer: Timer?
    private var liveTimers: [Timer] = []
    private var lastCPU: host_cpu_load_info?
    private var caffeinatePID: Int32?
    private var yabaiToken: Int32 = NOTIFY_TOKEN_INVALID
    private var powerSource: CFRunLoopSource?
    private let wifiPath = NWPathMonitor(requiredInterfaceType: .wifi)
    private var wifiUp: Bool?
    private var audioDevice = AudioObjectID(kAudioObjectUnknown)
    private let cache = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/sketchybar")
    private let pluginDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/sketchybar/plugins")

    init() {
        every(120) { [weak self] in self?.refreshSpaces() }   // safety net; events below do the real work
        every(1800) { [weak self] in self?.refreshBattery() }  // safety net; IOPS notifications do the real work
        scheduleClock()
        DistributedNotificationCenter.default().addObserver(forName: .init("com.eric.notchdock.debug.dnd"), object: nil, queue: .main) { [weak self] _ in self?.toggleDND() }
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let name = app?.localizedName ?? ""
            if self?.frontApp != name { self?.frontApp = name }
            self?.spacesSoon(urgent: true)
        }
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.spacesSoon(urgent: true)
        }
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification, NSWorkspace.didHideApplicationNotification,
                     NSWorkspace.didUnhideApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.spacesSoon() }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.now = Date(); self.scheduleClock()   // timers pause during sleep, so re-align the clock
            self.refreshBattery(); self.spacesSoon(); self.readAudio()
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let lp = ProcessInfo.processInfo.isLowPowerModeEnabled
            if lp != self.lowPower { self.lowPower = lp }
        }
        // yabai posts this (yabairc: notifyutil -p com.eric.notchdock.yabai) on window events.
        notify_register_dispatch("com.eric.notchdock.yabai", &yabaiToken, .main) { [weak self] _ in self?.spacesSoon() }
        observePower()
        observeAudio()
        observeWiFi()
        frontApp = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
        caffeinated = existingCaffeinate() != nil
        refreshSpaces(); refreshBattery(); refreshControls()
        scheduleAI()
        refreshAI(fetch: false)
        refreshAI(fetch: true)
    }

    private func every(_ s: TimeInterval, _ f: @escaping () -> Void) {
        timers.append(Self.timer(s, f))
    }

    @discardableResult
    private static func timer(_ s: TimeInterval, fire: Date? = nil, tolerance: TimeInterval? = nil, _ f: @escaping () -> Void) -> Timer {
        let t = Timer(fire: fire ?? Date().addingTimeInterval(s), interval: s, repeats: true) { _ in f() }
        t.tolerance = tolerance ?? s * 0.2
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    /// The bar shows hours and minutes, so tick once a minute, right after it changes.
    private func scheduleClock() {
        clockTimer?.invalidate()
        let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(second: 0), matchingPolicy: .nextTime)
            ?? Date().addingTimeInterval(60)
        clockTimer = Self.timer(60, fire: next.addingTimeInterval(0.05), tolerance: 0.5) { [weak self] in self?.now = Date() }
    }

    /// Usage numbers only show in a dropdown (which fetches on open), so background fetches
    /// can be rare: every 5 min on the charger, every 20 min on battery.
    private func scheduleAI() {
        aiTimer?.invalidate()
        aiTimer = Self.timer(charging ? 300 : 1200) { [weak self] in self?.refreshAI(fetch: true) }
    }

    /// One yabai refresh per burst of events (each refresh is 3 short yabai processes).
    /// urgent (you switched desktop or app): refresh at once, and once more at the end of the
    ///   burst only if more events came in meanwhile.
    /// otherwise (window created/moved/closed, app launched/quit; a window drag fires dozens):
    ///   wait for the burst to settle and refresh once.
    private var spacesBusy = false
    private var spacesMore = false
    private func spacesSoon(urgent: Bool = false) {
        if spacesBusy { spacesMore = true; return }
        spacesBusy = true
        if urgent { refreshSpaces() } else { spacesMore = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + (urgent ? 0.12 : 0.25)) { [weak self] in
            guard let self else { return }
            self.spacesBusy = false
            if self.spacesMore { self.spacesMore = false; self.refreshSpaces() }
        }
    }

    /// Called by the top bar when a dropdown opens or closes. CPU/RAM/temp/power are only
    /// sampled while the stats dropdown is visible.
    func setLive(_ open: Dropdown?) {
        liveTimers.forEach { $0.invalidate() }
        liveTimers = []
        guard open == .stats else { return }
        refreshAlertVolume()
        refreshLights()
        lastCPU = nil
        refreshStats()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.refreshStats() }
        liveTimers.append(Self.timer(3, tolerance: 0.5) { [weak self] in self?.refreshStats() })
        liveTimers.append(Self.timer(15, tolerance: 2) { [weak self] in
            self?.refreshSlowStats()
            self?.refreshAI(fetch: false)   // re-read the saved numbers (the status line updates them live)
        })
        // While the panel is open, ask the providers again every minute; the script itself still
        // spaces Claude API calls 5 min apart, Codex 25 s.
        liveTimers.append(Self.timer(60, tolerance: 5) { [weak self] in self?.refreshAI(fetch: true) })
    }

    // MARK: event sources

    private func observePower() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<BarData>.fromOpaque(ctx).takeUnretainedValue().refreshBattery()
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        powerSource = src
    }

    private func observeWiFi() {
        wifiPath.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            main {
                guard let self, up != self.wifiUp else { return }
                self.wifiUp = up
                if !up { if !self.wifi.isEmpty { self.wifi = "" }; return }
                if self.wifi.isEmpty { self.wifi = "Wi-Fi" }   // icon only needs up/down; name filled below
                self.refreshWiFiName()
            }
        }
        wifiPath.start(queue: DispatchQueue.global(qos: .utility))
    }

    private var wifiDevice: String?
    private func refreshWiFiName() {
        bg {
            let dev = self.wifiDevice ?? sh("networksetup -listallhardwareports | awk '/Wi-Fi/{getline; print $2}'")
            guard !dev.isEmpty else { return }
            let ssid = sh("ipconfig getsummary \(dev) | awk -F ' SSID : ' '/ SSID : / {print $2; exit}'")
            let ip = sh("ipconfig getifaddr \(dev)")
            main {
                self.wifiDevice = dev
                guard self.wifiUp != false else { return }
                let name = ssid.isEmpty ? "Wi-Fi" : ssid
                if name != self.wifi { self.wifi = name }
                if ip != self.ip { self.ip = ip }
            }
        }
    }

    private static let sys = AudioObjectID(kAudioObjectSystemObject)
    private static func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private lazy var audioChanged: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.readAudio() }

    private func observeAudio() {
        var a = Self.addr(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(Self.sys, &a, .main) { [weak self] _, _ in self?.attachAudioDevice() }
        attachAudioDevice()
    }

    private func attachAudioDevice() {
        let sels = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]
        if audioDevice != kAudioObjectUnknown {
            for sel in sels {
                var a = Self.addr(sel, kAudioDevicePropertyScopeOutput)
                AudioObjectRemovePropertyListenerBlock(audioDevice, &a, .main, audioChanged)
            }
        }
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = Self.addr(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(Self.sys, &a, 0, nil, &size, &dev)
        audioDevice = dev
        for sel in sels {
            var a = Self.addr(sel, kAudioDevicePropertyScopeOutput)
            if AudioObjectHasProperty(dev, &a) { AudioObjectAddPropertyListenerBlock(dev, &a, .main, audioChanged) }
        }
        readAudio()
    }

    private func readAudio() {
        guard audioDevice != kAudioObjectUnknown else { return }
        var vol = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
        var a = Self.addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        let hasVol = AudioObjectHasProperty(audioDevice, &a) && AudioObjectGetPropertyData(audioDevice, &a, 0, nil, &size, &vol) == noErr
        var mute = UInt32(0); size = UInt32(MemoryLayout<UInt32>.size)
        var m = Self.addr(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        let hasMute = AudioObjectHasProperty(audioDevice, &m) && AudioObjectGetPropertyData(audioDevice, &m, 0, nil, &size, &mute) == noErr
        if hasVol { let v = Int((vol * 100).rounded()); if v != volume { volume = v } }
        if hasMute { let mu = mute != 0; if mu != muted { muted = mu } }
    }

    // MARK: yabai spaces

    private var spacesGeneration = 0
    func refreshSpaces() {
        spacesGeneration += 1
        let gen = spacesGeneration
        bg {   // utility QoS: efficiency cores are plenty for three 10 ms queries
            // The three queries run side by side instead of one after another.
            var out = [Data](repeating: Data(), count: 3)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: 3) { i in
                let d = run(yabaiPath, ["-m", "query", ["--spaces", "--windows", "--displays"][i]])
                lock.lock(); out[i] = d; lock.unlock()
            }
            guard let sp = try? JSONSerialization.jsonObject(with: out[0]) as? [[String: Any]],
                  let wins = try? JSONSerialization.jsonObject(with: out[1]) as? [[String: Any]] else { return }
            // yabai numbers displays 1, 2, …; map them to CGDirectDisplayIDs so each screen's bar
            // can show only its own spaces.
            let disps = (try? JSONSerialization.jsonObject(with: out[2])) as? [[String: Any]] ?? []
            var displayID: [Int: UInt32] = [:]
            for d in disps { if let i = d["index"] as? Int, let id = d["id"] as? Int { displayID[i] = UInt32(id) } }
            var policy: [pid_t: Bool] = [:]
            func regular(_ pid: pid_t) -> Bool {
                if let r = policy[pid] { return r }
                let r = NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
                policy[pid] = r
                return r
            }
            var result: [SpaceInfo] = []
            for s in sp {
                guard let idx = s["index"] as? Int, idx <= 9 else { continue }
                var apps: [String] = []
                for w in wins where (w["space"] as? Int) == idx && (w["is-minimized"] as? Bool) != true {
                    // Only real apps: background helpers with overlay windows (Edges' outline,
                    // NotchDock itself) have no Dock icon and would show up as a blank square.
                    guard let pid = w["pid"] as? Int, regular(pid_t(pid)) else { continue }
                    if let a = w["app"] as? String, !apps.contains(a) {
                        if (w["has-focus"] as? Bool) == true { apps.insert(a, at: 0) } else { apps.append(a) }
                    }
                }
                result.append(SpaceInfo(id: idx, focused: (s["has-focus"] as? Bool) == true,
                                        visible: (s["is-visible"] as? Bool) == true,
                                        display: displayID[s["display"] as? Int ?? 0] ?? 0,
                                        fullscreen: (s["is-native-fullscreen"] as? Bool) == true, apps: apps))
            }
            // An older query finishing late must not undo a newer one (or a click's instant update).
            main { if gen == self.spacesGeneration, self.spaces != result { self.spaces = result } }
        }
    }

    /// Screens currently showing a full-screen app's desktop.
    var fullScreenDisplays: Set<UInt32> { Set(spaces.filter { $0.visible && $0.fullscreen }.map(\.display)) }

    func focusSpace(_ id: Int) {
        // Show the switch right away; yabai's answer confirms it a moment later.
        if let target = spaces.first(where: { $0.id == id }), !target.focused {
            spacesGeneration += 1
            spaces = spaces.map { s in
                var s = s
                if s.display == target.display { s.visible = s.id == id }
                s.focused = s.id == id
                return s
            }
        }
        bg { sh("yabai -m space --focus \(id)"); main { self.refreshSpaces() } }
    }

    // MARK: battery / caffeinate

    func refreshBattery() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return }
        let ac = (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPSACPowerValue
        var pct = batteryPct
        let list = (IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]) ?? []
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            pct = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
        }
        let lp = ProcessInfo.processInfo.isLowPowerModeEnabled
        if pct != batteryPct { batteryPct = pct }
        if lp != lowPower { lowPower = lp }
        if ac != charging { charging = ac; scheduleAI() }
    }

    private var caffeinatePIDFile: URL { cache.appendingPathComponent("caffeinate.pid") }

    private func existingCaffeinate() -> Int32? {
        guard let s = try? String(contentsOf: caffeinatePIDFile, encoding: .utf8),
              let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)), kill(pid, 0) == 0 else { return nil }
        return pid
    }

    /// Same pid file as the SketchyBar plugin, so the lid-sleep LaunchDaemon keeps working.
    func toggleCaffeinate() {
        if let pid = existingCaffeinate() {
            kill(pid, SIGTERM)
            try? FileManager.default.removeItem(at: caffeinatePIDFile)
            caffeinated = false
        } else {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
            p.arguments = ["-dims"]
            try? p.run()
            try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            try? "\(p.processIdentifier)".write(to: caffeinatePIDFile, atomically: true, encoding: .utf8)
            caffeinated = true
        }
    }

    // MARK: system stats

    func refreshStats() {
        var size = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        var info = host_cpu_load_info()
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(size)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &size) }
        }
        if r == KERN_SUCCESS, let last = lastCPU {
            let u = Double(info.cpu_ticks.0 - last.cpu_ticks.0), s = Double(info.cpu_ticks.1 - last.cpu_ticks.1)
            let i = Double(info.cpu_ticks.2 - last.cpu_ticks.2), n = Double(info.cpu_ticks.3 - last.cpu_ticks.3)
            let total = u + s + i + n
            if total > 0 { let c = Int((u + s + n) / total * 100); if c != cpu { cpu = c } }
        }
        lastCPU = info

        var vm = vm_statistics64()
        var vsize = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let vr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vsize)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &vsize) }
        }
        if vr == KERN_SUCCESS {
            let used = Double(vm.active_count + vm.wire_count + vm.compressor_page_count)
            let total = Double(ProcessInfo.processInfo.physicalMemory) / Double(vm_kernel_page_size)
            let r = Int(used / total * 100); if r != ram { ram = r }
        }
    }

    func refreshSlowStats() {
        bg {
            let helper = self.pluginDir.appendingPathComponent("helpers/mac_temp").path
            let t = FileManager.default.isExecutableFile(atPath: helper) ? sh("'\(helper)'") : ""
            var disk = "--"
            if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
               let free = v.volumeAvailableCapacityForImportantUsage {
                disk = String(format: "%.0f GB", Double(free) / 1e9)
            }
            let io = sh("ioreg -r -c AppleSmartBattery")
            func num(_ key: String) -> Double? {
                guard let r = io.range(of: "\"\(key)\"\\s*=\\s*(-?\\d+)", options: .regularExpression) else { return nil }
                return Double(io[r].split(separator: "=").last!.trimmingCharacters(in: .whitespaces))
            }
            let ext = io.contains("\"ExternalConnected\" = Yes")
            var charger = "0.0V"
            if ext, let r = io.range(of: #""AdapterVoltage"=(\d+)"#, options: .regularExpression),
               let mv = Double(io[r].split(separator: "=").last!) { charger = String(format: "%.1fV", mv / 1000) }
            var draw = "--W"
            if let r = io.range(of: #""SystemLoad"=(\d+)"#, options: .regularExpression),
               let mw = Double(io[r].split(separator: "=").last!), mw > 0 { draw = String(format: "%.1fW", mw / 1000) }
            else if let v = num("Voltage"), let a = num("Amperage") { draw = String(format: "%.1fW", abs(v * a) / 1e6) }
            main {
                let temp = t.isEmpty ? "--" : t
                if temp != self.temp { self.temp = temp }
                if disk != self.diskFree { self.diskFree = disk }
                if charger != self.charger { self.charger = charger }
                if draw != self.powerDraw { self.powerDraw = draw }
            }
        }
    }

    // MARK: controls

    func refreshControls() {
        bg {
            let a = sh("osascript -e 'set s to get volume settings' -e 'return ((output volume of s) as text) & \",\" & ((output muted of s) as text) & \",\" & ((input volume of s) as text)'")
                .split(separator: ",").map(String.init)
            let bt = sh("blueutil --connected --format json 2>/dev/null")
            let devices = ((try? JSONSerialization.jsonObject(with: Data(bt.utf8))) as? [[String: Any]] ?? [])
                .compactMap { $0["name"] as? String }
            main {
                self.refreshDND()
                if a.count == 3 {
                    let v = Int(a[0]) ?? 0, mu = a[1] == "true", mic = Int(a[2]) ?? 0
                    if v != self.volume { self.volume = v }
                    if mu != self.muted { self.muted = mu }
                    if mic != self.mic { self.mic = mic }
                }
                if devices != self.btDevices { self.btDevices = devices }
                self.refreshWiFiName()
            }
        }
    }

    func setVolume(_ v: Int) {
        volume = v
        bg { sh("osascript -e 'set volume output volume \(v)'") }
    }
    func toggleMute() {
        muted.toggle()
        let m = muted
        bg { sh("osascript -e 'set volume output muted \(m)'") }
    }
    func refreshLights() {
        let b = Backlight.level.map { Int(($0 * 100).rounded()) }
        let k = KeyLight.level.map { Int(($0 * 100).rounded()) }
        if b != brightness { brightness = b }
        if k != keyLight { keyLight = k }
    }
    func setBrightness(_ v: Int) { brightness = v; Backlight.level = Float(v) / 100 }
    func setKeyLight(_ v: Int) { keyLight = v; KeyLight.level = Float(v) / 100 }
    func setMic(_ v: Int) {
        mic = v
        bg { sh("osascript -e 'set volume input volume \(v)'") }
    }
    private var lastMic = 70
    @Published var dnd = false
    /// Focus state: an active assertion in the DoNotDisturb store means a Focus (DND) is on.
    func refreshDND() {
        bg {
            let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/DoNotDisturb/DB/Assertions.json")
            var on = false
            if let d = try? Data(contentsOf: url),
               let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               let data = j["data"] as? [[String: Any]] {
                on = data.contains { (($0["storeAssertionRecords"] as? [Any]) ?? []).isEmpty == false }
            }
            let readable = FileManager.default.isReadableFile(atPath: url.path)
            if !readable { wlog("dnd: can't read Assertions.json") }
            main { if readable, on != self.dnd { self.dnd = on } }
        }
    }
    /// Uses the "Toggle DND" shortcut (macOS has no public Focus API).
    func toggleDND() {
        let want = !dnd
        dnd = want
        bg {
            let out = sh("/usr/bin/shortcuts run 'Toggle DND' 2>&1")
            wlog("dnd: want=\(want) shortcuts said [\(out)]")
            Thread.sleep(forTimeInterval: 1.0)
            self.refreshDND()
        }
    }
    /// Notification / alert sounds (macOS "alert volume"), separate from the main volume.
    @Published var alertVolume = 100
    private var lastAlert = UserDefaults.standard.object(forKey: "lastAlertVolume") as? Int ?? 100
    func refreshAlertVolume() {
        bg {
            let v = Int(sh("osascript -e 'alert volume of (get volume settings)'").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 100
            main { if v != self.alertVolume { self.alertVolume = v } }
        }
    }
    func toggleAlertSound() {
        if alertVolume > 0 { lastAlert = alertVolume; UserDefaults.standard.set(lastAlert, forKey: "lastAlertVolume"); alertVolume = 0 }
        else { alertVolume = max(lastAlert, 25) }
        let v = alertVolume
        bg { sh("osascript -e 'set volume alert volume \(v)'") }
    }

    func toggleMic() {
        if mic > 0 { lastMic = mic; mic = 0 } else { mic = lastMic }
        let m = mic
        bg { sh("osascript -e 'set volume input volume \(m)'") }
    }

    // MARK: media

    func refreshMedia() {
        bg {
            let s = sh("media-control get --no-artwork 2>/dev/null")
            var m: MediaInfo?
            if let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any],
               let title = o["title"] as? String, !title.isEmpty {
                m = MediaInfo(title: title, artist: o["artist"] as? String ?? "",
                              bundle: o["bundleIdentifier"] as? String ?? "", playing: o["playing"] as? Bool ?? false)
            }
            main { if self.media != m { self.media = m } }
        }
    }
    func mediaCommand(_ c: String) {
        bg { sh("media-control \(c)"); Thread.sleep(forTimeInterval: 0.3); self.refreshMedia() }
    }

    // MARK: AI usage

    /// Fetching reuses the SketchyBar ai_usage.sh script (it owns the keychain/token logic and
    /// rate-limit backoff) and writes JSON caches; this app only reads them.
    /// Claude Switch: which Claude account (personal / company) the CLI and desktop app use.
    @Published var claudeAccount = BarData.readClaudeAccount()
    static func readClaudeAccount() -> String {
        let p = NSHomeDirectory() + "/.config/claude-switch/current"
        return (try? String(contentsOfFile: p, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) == "company" ? "company" : "personal"
    }
    func switchClaudeAccount() {
        claudeAccount = claudeAccount == "company" ? "personal" : "company"   // show it at once
        let target = claudeAccount
        bg {
            _ = sh("\"$HOME/.local/bin/claude-switch\" \(target) >/dev/null 2>&1")
            main { self.claudeAccount = BarData.readClaudeAccount() }
        }
    }

    func refreshAI(fetch: Bool, force: Bool = false) {
        bg {
            let script = self.pluginDir.appendingPathComponent("ai_usage.sh").path
            if fetch, FileManager.default.fileExists(atPath: script) {
                sh("'\(script)' >/dev/null 2>&1", env: ["NAME": "ai_footer", "SENDER": force ? "mouse.clicked" : "routine"])
            }
            var accounts: [AIAccount] = []
            // Name each sign-in by the account it really holds, not by its folder: a work address
            // is "Company", a public mail address is "Personal". Two folders signed in to the
            // same account are one row (the fresher reading wins).
            let home = FileManager.default.homeDirectoryForCurrentUser
            func email(_ path: String) -> String? {
                guard let d = try? Data(contentsOf: home.appendingPathComponent(path)),
                      let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                      let a = o["oauthAccount"] as? [String: Any] else { return nil }
                return (a["emailAddress"] as? String)?.lowercased()
            }
            let publicMail: Set<String> = ["gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "icloud.com", "me.com", "yahoo.com", "proton.me", "protonmail.com"]
            var byEmail: [String: Int] = [:]
            for (id, fallback, cfg) in [("personal", "Claude Personal", ".claude.json"), ("company", "Claude Company", ".claude-company/.claude.json")] {
                let mail = email(cfg)
                let title = mail.map { m in publicMail.contains(String(m.split(separator: "@").last ?? "")) ? "Claude Personal" : "Claude Company" } ?? fallback
                // Two sources per account: the usage API (polled slowly, it rate-limits hard) and the
                // live numbers Claude Code's status line saves on every render. Use the newer one.
                let api = "claude_\(id).json", live = "claude_live_\(id).json"
                let useLive = (self.modified(live) ?? .distantPast) > (self.modified(api) ?? .distantPast)
                let file = useLive ? live : api
                guard let o = self.json(file) as? [String: Any] else { continue }
                var a = AIAccount(id: id, title: title)
                a.fiveHour = Self.claudeMeter(o["five_hour"]); a.weekly = Self.claudeMeter(o["seven_day"])
                a.updated = self.modified(file); a.live = useLive
                if let m = mail, let i = byEmail[m] {      // same account as an earlier row
                    if (a.updated ?? .distantPast) > (accounts[i].updated ?? .distantPast) {
                        let keep = accounts[i].id; accounts[i] = a; _ = keep
                    }
                    continue
                }
                if let m = mail { byEmail[m] = accounts.count }
                accounts.append(a)
            }
            if let o = self.json("codex_usage.json") as? [String: Any], let rl = o["rate_limit"] as? [String: Any] {
                var a = AIAccount(id: "codex", title: "Codex" + ((o["plan_type"] as? String).map { " · \($0.capitalized)" } ?? ""))
                func m(_ k: String) -> UsageMeter {
                    let w = rl[k] as? [String: Any]
                    return UsageMeter(pct: (w?["used_percent"] as? NSNumber)?.doubleValue,
                                      reset: (w?["reset_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
                }
                a.fiveHour = m("primary_window"); a.weekly = m("secondary_window")
                a.updated = self.modified("codex_usage.json")
                if let r = self.json("codex_resets.json") as? [String: Any], let credits = r["credits"] as? [[String: Any]] {
                    let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                    a.extra = credits.filter { ($0["status"] as? String) == "available" }.map { c in
                        let exp = (c["expires_at"] as? String).flatMap { iso.date(from: $0) }
                        return "Reset credit" + (exp.map { " · expires \(Self.left($0))" } ?? "")
                    }
                }
                accounts.append(a)
            }
            // A window that has reset since the reading starts again from zero.
            for i in accounts.indices {
                for kp in [\AIAccount.fiveHour, \AIAccount.weekly] {
                    if let r = accounts[i][keyPath: kp].reset, r <= Date() { accounts[i][keyPath: kp] = UsageMeter(pct: 0, reset: nil) }
                }
            }
            let updated = accounts.compactMap(\.updated).max()
            main {
                if accounts != self.ai { self.ai = accounts }
                let acct = BarData.readClaudeAccount()
                if acct != self.claudeAccount { self.claudeAccount = acct }
                if updated != self.aiUpdated { self.aiUpdated = updated }
            }
        }
    }

    private func modified(_ name: String) -> Date? {
        (try? cache.appendingPathComponent(name).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func json(_ name: String) -> Any? {
        guard let d = try? Data(contentsOf: cache.appendingPathComponent(name)) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    private static func claudeMeter(_ v: Any?) -> UsageMeter {
        guard let o = v as? [String: Any] else { return UsageMeter() }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // resets_at: ISO text from the usage API, epoch seconds from Claude Code's status line.
        let reset = (o["resets_at"] as? String).flatMap { iso.date(from: $0) }
            ?? (o["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        return UsageMeter(pct: (o["utilization"] as? NSNumber)?.doubleValue, reset: reset)
    }

    static func left(_ d: Date) -> String {
        let s = Int(d.timeIntervalSinceNow)
        if s <= 0 { return "now" }
        if s >= 86400 { return "\(s / 86400)d\(s % 86400 / 3600)h" }
        if s >= 3600 { return String(format: "%dh%02dm", s / 3600, s % 3600 / 60) }
        return "\(s / 60)m"
    }
}

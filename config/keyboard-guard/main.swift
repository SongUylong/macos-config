// keyboard-guard: turns the Mac's built-in keyboard off while an external USB or Bluetooth
// keyboard is connected, and back on when it disconnects.
//
// Runs as root (a LaunchDaemon) because macOS only lets a privileged process take exclusive
// access ("seize") of the built-in keyboard. The trackpad is a separate device and keeps working.
// On/off switch: NotchDock's Settings creates or removes the flag file below.
// Cost: nothing at rest. macOS wakes it only when a keyboard connects or disconnects, or the flag changes.
import Foundation
import IOKit.hid

let flagDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "/Users/Shared/notchdock"
let flag = flagDir + "/disable-builtin-keyboard"

func log(_ s: String) { FileHandle.standardError.write("\(Date()) \(s)\n".data(using: .utf8)!) }

final class Guard {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    var builtIn: Set<IOHIDDevice> = [], external: Set<IOHIDDevice> = [], seized: Set<IOHIDDevice> = []

    func start() {
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
                                                kIOHIDDeviceUsageKey: kHIDUsage_GD_Keyboard] as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { c, _, _, d in
            Unmanaged<Guard>.fromOpaque(c!).takeUnretainedValue().added(d) }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { c, _, _, d in
            Unmanaged<Guard>.fromOpaque(c!).takeUnretainedValue().removed(d) }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    func prop(_ d: IOHIDDevice, _ k: String) -> Any? { IOHIDDeviceGetProperty(d, k as CFString) }

    func added(_ d: IOHIDDevice) {
        let name = prop(d, kIOHIDProductKey) as? String ?? ""
        let transport = prop(d, kIOHIDTransportKey) as? String ?? ""
        if (prop(d, "Built-In") as? Bool) == true || name.contains("Apple Internal") {
            builtIn.insert(d)
        } else if ["USB", "Bluetooth", "Bluetooth Low Energy"].contains(transport), !name.contains("Karabiner") {
            external.insert(d); log("external keyboard connected: \(name) (\(transport))")
        }
        apply()
    }

    func removed(_ d: IOHIDDevice) {
        if external.remove(d) != nil { log("external keyboard disconnected: \(prop(d, kIOHIDProductKey) as? String ?? "?")") }
        if builtIn.remove(d) != nil { seized.remove(d) }
        apply()
    }

    func apply() {
        let want = FileManager.default.fileExists(atPath: flag) && !external.isEmpty
        if want {
            for d in builtIn where !seized.contains(d) {
                let r = IOHIDDeviceOpen(d, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
                if r == kIOReturnSuccess { seized.insert(d); log("built-in keyboard off") }
                else { log("could not turn the built-in keyboard off (error \(String(r, radix: 16)))") }
            }
        } else if !seized.isEmpty {
            for d in seized { IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) }
            seized = []; log("built-in keyboard on")
        }
    }
}

let g = Guard()
g.start()

// Watch the flag's folder so turning the setting on or off applies at once (no polling).
try? FileManager.default.createDirectory(atPath: flagDir, withIntermediateDirectories: true,
                                         attributes: [.posixPermissions: 0o777])
let fd = Darwin.open(flagDir, O_EVTONLY)
let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
src.setEventHandler { g.apply() }
src.resume()

// Give the keyboard back if we're stopped.
var sigs: [DispatchSourceSignal] = []
for s in [SIGTERM, SIGINT] {
    signal(s, SIG_IGN)
    let ss = DispatchSource.makeSignalSource(signal: s, queue: .main)
    ss.setEventHandler { for d in g.seized { IOHIDDeviceClose(d, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) }; exit(0) }
    ss.resume(); sigs.append(ss)
}
CFRunLoopRun()

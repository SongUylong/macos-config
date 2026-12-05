import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

/// The Lumen volume display. macOS draws its own grey bubble for the volume keys and offers no
/// way to restyle it, so the keys are taken over here: this sets the volume itself (same 16
/// steps; Shift+Option gives quarter steps) and shows a pixel panel under the top bar instead.
/// Only volume up / down / mute are handled. If the output device has no volume control
/// (some HDMI displays) the key is passed on to macOS untouched.
/// Turn it off with: defaults write com.eric.notchdock lumenVolumeHUD -bool false
final class VolumeHUDController {
    private var tap: CFMachPort?
    private var panel: FloatingPanel?
    private let model = VolumeHUDModel()
    private var hideWork: DispatchWorkItem?

    init() {
        if UserDefaults.standard.object(forKey: "lumenVolumeHUD") as? Bool == false { return }
        installTap()
    }

    // MARK: keys

    private func installTap() {
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED: media keys
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, ctx in
            guard let ctx else { return Unmanaged.passUnretained(event) }
            let c = Unmanaged<VolumeHUDController>.fromOpaque(ctx).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let t = c.tap { CGEvent.tapEnable(tap: t, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
                return Unmanaged.passUnretained(event)
            }
            let key = (ns.data1 & 0xFFFF0000) >> 16
            let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
            guard key == 0 || key == 1 || key == 7 else { return Unmanaged.passUnretained(event) } // up, down, mute
            guard Audio.hasVolume else { return Unmanaged.passUnretained(event) }
            if down {
                let fine = ns.modifierFlags.contains(.option) && ns.modifierFlags.contains(.shift)
                c.handle(key: key, fine: fine)
            }
            return nil // swallowed: macOS does not show its own bubble
        }, userInfo: me)
        guard let tap else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in self?.installTap() }
            return
        }
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func handle(key: Int, fine: Bool) {
        let step: Float = fine ? 1.0 / 64 : 1.0 / 16
        var v = Audio.volume
        var muted = Audio.muted
        switch key {
        case 0: // up
            if muted { muted = false; Audio.muted = false }
            v = min(1, (v / step).rounded() * step + step)
            Audio.volume = v
        case 1: // down
            v = max(0, (v / step).rounded() * step - step)
            Audio.volume = v
            if muted, v > 0 { muted = false; Audio.muted = false }
        default: // mute
            muted.toggle(); Audio.muted = muted
        }
        show(volume: v, muted: muted)
    }

    // MARK: panel

    private func show(volume: Float, muted: Bool) {
        model.volume = volume
        model.muted = muted
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        if panel == nil {
            let p = FloatingPanel(rect: .zero, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3))
            p.ignoresMouseEvents = true
            p.contentView = NSHostingView(rootView: VolumeHUDView(model: model))
            panel = p
        }
        guard let panel else { return }
        let size = CGSize(width: 356, height: 56)
        let f = screen.frame
        panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - 62 - size.height, width: size.width, height: size.height), display: true)
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                panel.animator().alphaValue = 0
            }, completionHandler: { if panel.alphaValue == 0 { panel.orderOut(nil) } })
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }
}

final class VolumeHUDModel: ObservableObject {
    @Published var volume: Float = 0
    @Published var muted = false
}

/// Pixel panel: speaker sprite, 16 gold cells, and the level as a number.
private struct VolumeHUDView: View {
    @ObservedObject var model: VolumeHUDModel
    var body: some View {
        let silent = model.muted || model.volume <= 0.001
        let lit = Int((model.volume * 16).rounded())
        HStack(spacing: 12) {
            PixelSprite(rows: silent ? BarSprites.volMuted : model.volume < 0.5 ? BarSprites.volLow : BarSprites.volHigh,
                        colors: ["x": silent ? Lumen.textDim : Lumen.text, "r": Lumen.red], pixel: 3)
                .frame(width: 24, height: 21)
            HStack(spacing: 3) {
                ForEach(0..<16, id: \.self) { i in
                    Rectangle()
                        .fill(i < lit ? (model.muted ? Lumen.lavender.opacity(0.45) : (i >= 14 ? Lumen.goldShine : Lumen.gold)) : Lumen.meterOff)
                        .frame(width: 11, height: 12)
                        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(i < lit && !model.muted ? 0.28 : 0.05)).frame(height: 2) }
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.black.opacity(0.25)).frame(height: 2) }
                }
            }
            Text(model.muted ? "OFF" : "\(Int((model.volume * 100).rounded()))")
                .font(Lumen.hud(14))
                .foregroundStyle(model.muted ? Lumen.textDim : Lumen.gold)
                .frame(width: 40, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .frame(width: 356, height: 56)
        .background(PixelFrame(unit: 2, fill: Lumen.panel, border: Lumen.lavender, fillOpacity: 0.97))
    }
}

/// The default output device's volume and mute, straight from CoreAudio (no osascript).
private enum Audio {
    private static let sys = AudioObjectID(kAudioObjectSystemObject)
    private static func addr(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
    private static var device: AudioObjectID {
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var a = addr(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &dev)
        return dev
    }
    private static var volAddr: AudioObjectPropertyAddress { addr(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput) }
    private static var muteAddr: AudioObjectPropertyAddress { addr(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput) }

    static var hasVolume: Bool {
        let dev = device
        var a = volAddr
        var settable: DarwinBoolean = false
        return dev != kAudioObjectUnknown && AudioObjectHasProperty(dev, &a)
            && AudioObjectIsPropertySettable(dev, &a, &settable) == noErr && settable.boolValue
    }
    static var volume: Float {
        get {
            var v = Float32(0), size = UInt32(MemoryLayout<Float32>.size)
            var a = volAddr
            AudioObjectGetPropertyData(device, &a, 0, nil, &size, &v)
            return v
        }
        set {
            var v = Float32(min(max(newValue, 0), 1))
            var a = volAddr
            AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        }
    }
    static var muted: Bool {
        get {
            var m = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
            var a = muteAddr
            let dev = device
            guard AudioObjectHasProperty(dev, &a) else { return false }
            AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &m)
            return m != 0
        }
        set {
            var m: UInt32 = newValue ? 1 : 0
            var a = muteAddr
            let dev = device
            guard AudioObjectHasProperty(dev, &a) else { return }
            AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        }
    }
}

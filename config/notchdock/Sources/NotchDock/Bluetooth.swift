import IOBluetooth
import SwiftUI

/// Bluetooth control for the controls dropdown, through blueutil: power, paired devices, connect.
final class BluetoothModel: ObservableObject {
    struct Device: Identifiable, Equatable {
        var id: String { address }
        let name: String
        let address: String
        let connected: Bool
    }
    @Published var powered = false
    @Published var devices: [Device] = []
    @Published var busy: String?
    @Published var error: String?
    private let q = DispatchQueue(label: "notchdock.bt", qos: .userInitiated)
    private var lastRefresh = Date.distantPast

    // Power on/off lives in IOBluetooth but isn't in its public headers; look it up at runtime.
    private typealias GetPower = @convention(c) () -> Int32
    private typealias SetPower = @convention(c) (Int32) -> Void
    private static let lib = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW)
    private static let getPower = dlsym(lib, "IOBluetoothPreferenceGetControllerPowerState").map { unsafeBitCast($0, to: GetPower.self) }
    private static let setPowerFn = dlsym(lib, "IOBluetoothPreferenceSetControllerPowerState").map { unsafeBitCast($0, to: SetPower.self) }

    init() { refresh() }   // first IOBluetooth use makes macOS ask for Bluetooth permission once

    func refresh() {
        lastRefresh = Date()
        q.async {
            let p = (Self.getPower?() ?? 0) != 0
            let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
            let list = paired.compactMap { d -> Device? in
                guard let a = d.addressString else { return nil }
                return Device(name: d.name ?? a, address: a, connected: d.isConnected())
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            main {
                if p != self.powered { self.powered = p }
                if list != self.devices { withAnimation(.easeOut(duration: 0.2)) { self.devices = list } }
            }
        }
    }
    func refreshIfStale() { if Date().timeIntervalSince(lastRefresh) > 5 { refresh() } }

    func setPower(_ on: Bool) {
        powered = on; error = nil
        q.async {
            Self.setPowerFn?(on ? 1 : 0)
            Thread.sleep(forTimeInterval: 1.2)
            let now = (Self.getPower?() ?? 0) != 0
            main {
                if now != on { self.error = "Couldn't turn Bluetooth \(on ? "on" : "off")" }
                self.refresh()
            }
        }
    }

    func toggle(_ d: Device) {
        busy = d.address; error = nil
        q.async {
            var ok = false
            if let dev = IOBluetoothDevice(addressString: d.address) {
                ok = d.connected ? dev.closeConnection() == kIOReturnSuccess
                                 : dev.openConnection() == kIOReturnSuccess
            }
            main {
                self.busy = nil
                if ok, let i = self.devices.firstIndex(of: d) {   // show the new state right away
                    self.devices[i] = Device(name: d.name, address: d.address, connected: !d.connected)
                } else if !ok { self.error = "Couldn't \(d.connected ? "disconnect" : "connect") \(d.name)" }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.refresh() }
            }
        }
    }
}

struct BluetoothSection: View {
    @ObservedObject var bt: BluetoothModel
    @ObservedObject private var net = NetExpand.shared
    private var expanded: Bool { net.open == "bt" }
    private var sorted: [BluetoothModel.Device] { bt.devices.filter(\.connected) + bt.devices.filter { !$0.connected } }
    private var summary: String {
        guard bt.powered else { return "off" }
        let on = bt.devices.filter(\.connected).map(\.name)
        return on.isEmpty ? "no device" : on.count == 1 ? on[0] : "\(on.count) connected"
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            NetHeader(title: "Bluetooth", summary: summary,
                      summaryColor: bt.powered && bt.devices.contains(where: \.connected) ? Lumen.gold : Lumen.textDim.opacity(0.6),
                      expanded: expanded, powered: bt.powered,
                      icon: { Image(systemName: "bolt.horizontal.circle").font(.system(size: 13, weight: .bold)).foregroundStyle(bt.powered ? Mocha.blue : Mocha.red) },
                      onToggle: { bt.setPower(!bt.powered) },
                      onExpand: { net.toggle("bt"); if net.open == "bt" { bt.refreshIfStale() } })
            VStack(alignment: .leading, spacing: 2) {
                if bt.devices.isEmpty {
                    Text("no paired devices").font(Lumen.font(13)).foregroundStyle(Lumen.textDim).padding(.leading, 36).frame(height: 30)
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) { ForEach(sorted) { device($0) } }
                    }
                    .frame(height: CGFloat(min(bt.devices.count, 6)) * 30)
                }
                if let e = bt.error {
                    Text(e).font(Lumen.font(12, bold: true)).foregroundStyle(Mocha.red).padding(.horizontal, 36)
                }
            }
            .frame(height: bt.powered && expanded ? nil : 0, alignment: .top)
            .clipped()
            .opacity(bt.powered && expanded ? 1 : 0)
            .allowsHitTesting(bt.powered && expanded)
        }
        .animation(.smooth(duration: 0.22), value: expanded)
        .animation(.smooth(duration: 0.22), value: bt.devices.count)
        .animation(.smooth(duration: 0.22), value: bt.powered)
        .onAppear { bt.refreshIfStale() }
    }

    private func device(_ d: BluetoothModel.Device) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon(d.name)).font(Lumen.font(12, bold: true))
                .foregroundStyle(d.connected ? Lumen.gold : Mocha.overlay0).frame(width: 18)
            Text(d.name).font(Lumen.font(14, bold: d.connected))
                .foregroundStyle(d.connected ? Lumen.gold : Lumen.text).lineLimit(1)
            Spacer()
            ZStack(alignment: .trailing) {
                if bt.busy == d.address { PixelSpinner() }
                else if d.connected { Text("CONNECTED").font(Lumen.hud(10)).foregroundStyle(Lumen.gold) }
            }.frame(width: 70, alignment: .trailing)
        }
        .padding(.leading, 30).padding(.trailing, 12).frame(height: 30)
        .background(RowHover(active: d.connected))
        .contentShape(Rectangle())
        .onTapGesture { if bt.busy == nil { bt.toggle(d) } }
    }

    private func icon(_ n: String) -> String {
        let s = n.lowercased()
        if s.contains("airpods") { return "airpods" }
        if s.contains("keyboard") { return "keyboard" }
        if s.contains("mouse") { return "computermouse" }
        if s.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if s.contains("buds") || s.contains("head") || s.contains("phone") { return "headphones" }
        return "dot.radiowaves.left.and.right"
    }
}

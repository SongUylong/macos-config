import Carbon
import AppKit
import Combine
import SwiftUI
import notify

/// `.stats` is the Lumen control center (controls + sound + network + AI usage + system + power in
/// one panel; BarData samples live stats while it is open). `.calendar` opens from the clock.
/// `.controls` / `.ai` are kept for older call sites and show the same control center.
enum Dropdown: String { case controls, stats, ai, calendar }

final class TopBarState: ObservableObject {
    @Published var open: Dropdown?
    let calendar = CalendarModel()
    let wifi = WiFiModel()
    let bt = BluetoothModel()
}

extension Lumen {
    /// Body text inside panels (ControlCenter.qml's Label): CaskaydiaCove Propo.
    static func barLabel(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom("CaskaydiaCove Nerd Font Propo", fixedSize: size).weight(bold ? .bold : .regular)
    }
}

// MARK: building blocks (ported from Lumen's QML components)

struct AppIcon: View {
    let name: String
    var size: CGFloat = 16
    var body: some View {
        Image(nsImage: Self.icon(for: name)).resizable().interpolation(.high).frame(width: size, height: size)
    }
    private static var cache: [String: NSImage] = [:]
    static func icon(for name: String) -> NSImage {
        if let i = cache[name] { return i }
        let ws = NSWorkspace.shared
        let img: NSImage
        if let app = ws.runningApplications.first(where: { $0.localizedName == name }), let i = app.icon { img = i }
        else if let p = ws.fullPath(forApplication: name) { img = ws.icon(forFile: p) }
        else { img = NSImage(systemSymbolName: "app", accessibilityDescription: nil)! }
        cache[name] = img
        return img
    }
    static func bundleIcon(_ id: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}

/// Segmented meter, like the bar's HP/MP bars (ControlCenter.qml Meter). pct is 0...100.
struct Meter: View {
    let pct: Double
    var segments = 14
    var body: some View {
        let lit = Int((min(max(pct, 0), 100) / 100 * Double(segments)).rounded())
        HStack(spacing: 2) {
            ForEach(0..<segments, id: \.self) { i in
                let at = Double(i + 1) / Double(segments)
                Rectangle().fill(i >= lit ? Lumen.panelLight : at > 0.8 ? Lumen.red : at > 0.55 ? Lumen.gold : Lumen.green)
                    .frame(width: 7, height: 12)
            }
        }
    }
}

/// Draggable segmented slider (ControlCenter.qml Slider), 0...100. Lit segments are gold and taller.
struct BarSlider: View {
    @Binding var value: Double
    var color: Color = Lumen.gold   // kept for older call sites; Lumen sliders are always gold
    var onCommit: (Double) -> Void
    var body: some View {
        GeometryReader { g in
            let n = max(8, Int(g.size.width / 10))
            let lit = Int((min(100, max(0, value)) / 100 * Double(n)).rounded())
            let sw = g.size.width / CGFloat(n)
            HStack(spacing: 0) {
                ForEach(0..<n, id: \.self) { i in
                    Rectangle().fill(i < lit ? (i == lit - 1 ? Lumen.goldShine : Lumen.gold) : Lumen.panelLight)
                        .frame(width: max(1, sw - 3), height: i < lit ? 18 : 12)
                        .frame(width: sw, height: 18, alignment: .leading)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value = Double(min(100, max(0, $0.location.x / g.size.width * 100))) }
                .onEnded { _ in onCommit(value) })
        }.frame(height: 18)
    }
}

/// Section box with a HUD title (ControlCenter.qml Card). With `summary` set the card is
/// collapsible: closed it is one line (title, summary, caret) and a click on the header opens it.
/// Open/closed is remembered per card in UserDefaults ("cc.open.<TITLE>").
struct LumenCard<Content: View>: View {
    let title: String
    var summary: String? = nil
    var startsOpen = false
    @ViewBuilder var content: Content
    @ViewState private var open: Bool? = nil
    private var key: String { "cc.open." + title }
    private var isOpen: Bool {
        guard summary != nil else { return true }
        return open ?? (UserDefaults.standard.object(forKey: key) as? Bool ?? startsOpen)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(title).font(Lumen.hud(14)).foregroundStyle(Lumen.lavender)
                if let summary {
                    if !isOpen { Text(summary).font(Lumen.barLabel(12)).foregroundStyle(Lumen.textDim).lineLimit(1) }
                    Spacer(minLength: 0)
                    PixelSprite(rows: isOpen ? BarSprites.caretUp : BarSprites.caretDown,
                                colors: ["x": isOpen ? Lumen.gold : Lumen.textDim])
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                guard summary != nil else { return }
                let next = !isOpen
                withAnimation(.easeOut(duration: 0.18)) { open = next }
                UserDefaults.standard.set(next, forKey: key)
            }
            if isOpen { content }
        }
        .padding(.horizontal, 12).padding(.top, 7).padding(.bottom, isOpen ? 10 : 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PixelBox(fill: Lumen.panel, bevel: false))
    }
}

/// Quick-toggle tile (ControlCenter.qml Tile): violet while active, gold outline on hover.
/// Bluetooth on/off with the connected device's name.
struct BluetoothTile: View {
    @ObservedObject var bt: BluetoothModel
    var body: some View {
        let dev = bt.devices.first { $0.connected }?.name
        LumenTile(symbol: "dot.radiowaves.left.and.right", label: "BLUETOOTH",
                  state: !bt.powered ? "off" : dev ?? "on", active: bt.powered) { bt.setPower(!bt.powered) }
    }
}

/// A tile that flips one of the app's own on/off settings.
struct PrefTile: View {
    let key: String, symbol: String, label: String, on: String, off: String
    @ViewState private var value = false
    var body: some View {
        LumenTile(symbol: symbol, label: label, state: value ? on : off, active: value) {
            value.toggle(); UserDefaults.standard.set(value, forKey: key)
        }
        .onAppear { value = UserDefaults.standard.bool(forKey: key) }
    }
}

struct LumenTile: View {
    let symbol: String
    let label: String
    let state: String
    var active = false
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 19, weight: .bold)).frame(width: 30, height: 32)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(Lumen.hud(14)).foregroundStyle(Lumen.text).lineLimit(1).minimumScaleFactor(0.6)
                Text(state).font(Lumen.barLabel(11)).foregroundStyle(active ? Lumen.goldShine : Lumen.textDim).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity).frame(height: 48)
        .background(PixelBox(outline: hover ? Lumen.gold : Lumen.ink,
                             fill: active ? Lumen.violet : hover ? Lumen.panelLight : Lumen.panelHover))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: action)
    }
}

/// Small pixel icon button (ControlCenter.qml IconButton); `warn` turns it red (second-click confirm).
struct LumenIconButton: View {
    let symbol: String
    let tip: String
    var warn = false
    var width: CGFloat = 44
    var height: CGFloat = 40
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: height > 36 ? 16 : 14, weight: .bold)).foregroundStyle(Lumen.text)
            .frame(width: width, height: height)
            .background(PixelBox(outline: hover ? Lumen.gold : Lumen.ink,
                                 fill: warn ? Lumen.red : hover ? Lumen.panelLight : Lumen.panelHover))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
            .help(tip)
    }
}

/// A stat line: HUD label, optional segment meter, value text (ControlCenter.qml StatRow).
struct LumenStatRow: View {
    let name: String
    var pct: Double? = nil
    let detail: String
    var body: some View {
        HStack(spacing: 10) {
            Text(name).font(Lumen.hud(14)).foregroundStyle(Lumen.lavender).frame(width: 60, alignment: .leading)
            if let pct { Meter(pct: pct) }
            Spacer(minLength: 0)
            Text(detail).font(Lumen.barLabel(13)).foregroundStyle(Lumen.textDim).lineLimit(1)
        }
    }
}

/// A small pixel chip (the OUTPUT / INPUT pickers in ControlCenter.qml): gold when selected.
struct LumenChip: View {
    let text: String
    var selected = false
    let action: () -> Void
    @ViewState private var hover = false
    var body: some View {
        Text(text).font(Lumen.barLabel(12)).foregroundStyle(selected ? Lumen.ink : Lumen.text).lineLimit(1)
            .padding(.horizontal, 10).frame(height: 26)
            .background(PixelBox(fill: selected ? Lumen.gold : hover ? Lumen.panelLight : Lumen.panelHover, bevel: false))
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .onTapGesture(perform: action)
    }
}

/// Lumen's mascot (Slime.qml): a little pixel slime. Idle it sits still (no timers, nothing to
/// wake the app); while hovered it turns pink/gold and hops. Click opens the launcher.
struct Slime: View {
    let action: () -> Void
    @ViewState private var excited = false
    @ViewState private var bob: CGFloat = 0
    static let idle = [
        "....OOOO....",
        "..OOggggOO..",
        ".OgwwggggggO",
        ".OgwgggggggO",
        "OgggEgggEggO",
        "OgggEgggEggO",
        "OgppggggppgO",
        "OggggggggggO",
        ".OOOOOOOOOO.",
    ]
    var body: some View {
        PixelSprite(rows: Self.idle, colors: ["O": Lumen.ink, "g": excited ? Lumen.pink : Lumen.violet, "w": Lumen.shine,
                                              "E": Lumen.ink, "p": excited ? Lumen.gold : Lumen.pink])
            .offset(y: 2 - bob)
            .frame(width: 24, height: 22)
            .padding(4).contentShape(Rectangle()).padding(-4)
            .onHover { h in
                excited = h
                // The hop only runs while the pointer is on the slime; it ends with the hover.
                if h { withAnimation(.easeOut(duration: 0.18).repeatForever(autoreverses: true)) { bob = 4 } }
                else { withAnimation(.easeIn(duration: 0.2)) { bob = 0 } }
            }
            .onTapGesture(perform: action)
            .help("Launcher")
    }
}

/// One game "level block" per workspace (Workspaces.qml): the current one is a gold block that
/// pops when you land on it, occupied ones are violet, empty ones are dark. Click to switch.
struct WorkspaceBlock: View {
    let space: SpaceInfo
    let action: () -> Void
    @ViewState private var pop: CGFloat = 0
    @ViewState private var hover = false
    var body: some View {
        let cur = space.focused, occ = !space.apps.isEmpty
        ZStack {
            // A lavender outline marks the space showing on another screen (macOS only).
            PixelBox(outline: !cur && space.visible ? Lumen.lavender : Lumen.ink,
                     fill: cur ? Lumen.gold : occ ? Lumen.violet : Lumen.panelLight,
                     shine: cur ? Lumen.goldShine : nil, shade: cur ? Lumen.goldShade : nil)
            Text("\(space.id)").font(Lumen.hud(16)).foregroundStyle(cur ? Lumen.ink : occ ? Lumen.text : Lumen.textDim)
        }
        .frame(width: 26, height: 24)
        .opacity(cur || occ || hover ? 1 : 0.75)
        .offset(y: -pop)
        .frame(width: 26, height: 28)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture(perform: action)
        .help(space.apps.isEmpty ? "Workspace \(space.id)" : space.apps.joined(separator: ", "))
        .onChange(of: space.focused) { _, now in
            guard now else { return }
            withAnimation(.easeOut(duration: 0.09)) { pop = 5 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                withAnimation(.interpolatingSpring(stiffness: 420, damping: 11)) { pop = 0 }
            }
        }
    }
}

/// Pixel icons for the status button (hand-drawn stand-ins for Lumen's pixel icon theme).
enum BarSprites {
    static let wifi = ["..xxxx..", ".x....x.", "x..xx..x", "..x..x..", "........", "...xx...", "...xx..."]
    static let volHigh = ["...x..x.", "..xx...x", "xxxx.x.x", "xxxx.x.x", "xxxx.x.x", "..xx...x", "...x..x."]
    static let volLow = ["...x....", "..xx....", "xxxx.x..", "xxxx.x..", "xxxx.x..", "..xx....", "...x...."]
    static let volMuted = ["...x....", "..xx....", "xxxx.r.r", "xxxx..r.", "xxxx.r.r", "..xx....", "...x...."]
    static let moon = ["..xxx...", ".xx.....", "xx......", "xx......", "xx.....x", ".xx...xx", "..xxxxx."]
    static let cup = ["..x.x...", ".x.x....", "xxxxxx..", "xxxxxxxx", "xxxxxx.x", "xxxxxxx.", ".xxxx..."]
    static let bolt = ["..x", ".xx", "xxx", "xx.", "x.."]
    static let caretDown = ["xxxxx", ".xxx.", "..x.."], caretUp = ["..x..", ".xxx.", "xxxxx"]
    static let cursor = ["x...", "xx..", "xxx.", "xx..", "x..."]
    /// Battery outline with 8 fill cells.
    static func battery(_ pct: Int) -> [String] {
        let n = max(pct > 4 ? 1 : 0, Int((Double(min(max(pct, 0), 100)) / 100 * 8).rounded()))
        let inner = "x" + String(repeating: "f", count: n) + String(repeating: ".", count: 8 - n) + "x"
        return ["xxxxxxxxxx.", inner + ".", inner + "x", inner + "x", inner + ".", "xxxxxxxxxx."]
    }
}

// MARK: the bar

struct TopBarView: View {
    @ObservedObject var data: BarData
    @ObservedObject var menuBar: MenuBarModel
    @ObservedObject var state: TopBarState
    @ViewState private var hoveringApp = false
    @ViewState private var hoveringStatus = false
    @ViewState private var confirm = ""          // power action waiting for a second click
    let notchGap: CGFloat   // width reserved for the hardware notch (0 if none)
    var displayID: UInt32 = 0   // screen this bar sits on; 0 = show every space
    var dropdownOnly = false

    static let stripHeight: CGFloat = 36      // + 4 pt of pixel border = yabai's external_bar 40
    private static let dateWidth: CGFloat = 128, timeWidth: CGFloat = 166

    /// The spaces that live on this bar's screen (all of them if yabai's mapping is unknown).
    private var spaces: [SpaceInfo] {
        let mine = data.spaces.filter { $0.display == displayID }
        return displayID == 0 || mine.isEmpty ? data.spaces : mine
    }

    private var controlOpen: Bool { state.open != nil && state.open != .calendar }

    var body: some View {
        if dropdownOnly {
            // Lives in its own window under the bar, top-aligned so it never moves the bar.
            VStack(spacing: 0) { dropdown; Spacer(minLength: 0) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: state.open == .calendar ? .top : .topTrailing)
                .foregroundStyle(Lumen.text)
                .environment(\.colorScheme, .dark)
                .ignoresSafeArea()
        } else {
            barBody
        }
    }

    /// The Lumen panel: a dark strip across the screen with the pixel frame's bottom edge
    /// (lavender border, ink outline). No glass.
    private var barBody: some View {
        VStack(spacing: 0) {
            GeometryReader { g in
                if notchGap > 0 {
                    // Notch screen: the centre is hidden, so the clock is split around the notch
                    // (date on its left, time on its right). Each side gets exactly the room beside it.
                    let side = max(0, (g.size.width - notchGap - 20) / 2)
                    HStack(spacing: 0) {
                        HStack(spacing: 0) {
                            ViewThatFits(in: .horizontal) { left(.full); left(.medium); left(.compact) }
                                .frame(width: max(0, side - Self.dateWidth), alignment: .leading)
                            dateText.frame(width: Self.dateWidth, alignment: .trailing)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 0) {
                            timeText.frame(width: Self.timeWidth, alignment: .leading)
                            ViewThatFits(in: .horizontal) { right(.full); right(.medium); right(.compact) }
                                .frame(width: max(0, side - Self.timeWidth), alignment: .trailing)
                        }
                    }
                    .frame(height: g.size.height)
                } else {
                    // No notch: clock dead centre, exactly like Lumen.
                    let clockW = Self.dateWidth + 14 + Self.timeWidth
                    let side = max(0, (g.size.width - clockW - 24) / 2)
                    ZStack {
                        HStack(spacing: 0) {
                            ViewThatFits(in: .horizontal) { left(.full); left(.medium); left(.compact) }
                                .frame(width: side, alignment: .leading)
                            Spacer(minLength: 0)
                            ViewThatFits(in: .horizontal) { right(.full); right(.medium); right(.compact) }
                                .frame(width: side, alignment: .trailing)
                        }
                        HStack(spacing: 14) { dateText; timeText }.fixedSize()
                    }
                    .frame(height: g.size.height)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: Self.stripHeight)
            .background(Lumen.panel.opacity(0.96))
            Rectangle().fill(Lumen.lavender).frame(height: 2)
            Rectangle().fill(Lumen.ink).frame(height: 2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Lumen.text)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    /// How much detail fits: full, then fewer icons and shorter labels, then the bare minimum.
    enum Density: Int { case full, medium, compact }

    // MARK: left: slime, app name, workspaces

    private func left(_ d: Density) -> some View {
        HStack(spacing: d == .compact ? 8 : 14) {
            Slime { (NSApp.delegate as? AppDelegate)?.launcher?.toggle() }

            // Pixel "▶" cursor + the front app's name. Hover or click opens the app's menus
            // (the old Potato pill's behaviour).
            HStack(spacing: 6) {
                PixelSprite(rows: BarSprites.cursor, colors: ["x": data.frontApp.isEmpty ? Lumen.textDim : Lumen.gold])
                if d != .compact {
                    Text(Self.clip(data.frontApp.isEmpty ? "Desktop" : data.frontApp, d == .full ? 20 : 11))
                        .font(Lumen.font(17, bold: true)).foregroundStyle(Lumen.text).lineLimit(1)
                }
                if !menuBar.trusted, d == .full {
                    Text("allow menus").font(Lumen.hud(12)).foregroundStyle(Lumen.gold)
                }
            }
            .contentShape(Rectangle())
            .onHover { h in
                hoveringApp = h
                guard h else { return }
                // Short delay so just passing over the name doesn't open the menu.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                    guard hoveringApp, !menuBar.menus.isEmpty else { return }
                    hoveringApp = false
                    menuBar.refreshMenus()
                    menuBar.combinedMenu().popUp(positioning: nil, at: Self.potatoPoint(), in: nil)
                }
            }
            .onTapGesture {
                if menuBar.menus.isEmpty { menuBar.requestTrust() }
                else { menuBar.combinedMenu().popUp(positioning: nil, at: Self.potatoPoint(), in: nil) }
            }

            HStack(spacing: 4) {
                ForEach(spaces) { s in WorkspaceBlock(space: s) { data.focusSpace(s.id) } }
            }
        }
        .fixedSize()
    }

    /// Step to the next (+1) or previous (-1) workspace of this screen, wrapping (scroll on the bar).
    func stepSpace(_ delta: Int) {
        let list = spaces
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.focused } ?? list.firstIndex { $0.visible } ?? 0
        data.focusSpace(list[(i + delta + list.count) % list.count].id)
    }

    /// Where the app menu opens: under the app name at the bar's left edge.
    static func potatoPoint() -> NSPoint {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        return NSPoint(x: screen.frame.minX + 44, y: screen.frame.maxY - 44)
    }

    /// Menus open just under the bar, left-aligned with the pointer.
    static func menuPoint() -> NSPoint {
        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(m) } ?? NSScreen.main!
        return NSPoint(x: m.x - 12, y: screen.frame.maxY - 44)
    }

    /// Short label for the keyboard layout, like the system menu's icon (A, 拼, ក…).
    static func inputLabel(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("pinyin") { return "拼" }
        if n.contains("khmer") { return "ក" }
        if n == "abc" || n.hasPrefix("u.s") || n.hasPrefix("british") { return "A" }
        return String(name.prefix(2))
    }

    // MARK: centre: retro clock (Clock.qml)

    private static let dateFormat: DateFormatter = { let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f }()

    /// "SAT 5 DEC" in the HUD font.
    private var dateText: some View {
        Text(Self.dateFormat.string(from: data.now).uppercased())
            .font(Lumen.hud(16)).foregroundStyle(Lumen.textDim).lineLimit(1).fixedSize()
            .padding(.horizontal, 6)
            .contentShape(Rectangle())
            .onTapGesture { state.open = state.open == .calendar ? nil : .calendar }
    }

    /// "2:00 PM": always 12-hour, gold colon and AM/PM. The colon stays lit: Lumen blinks it
    /// every 500 ms, which here would wake the app twice a second for nothing.
    private var timeText: some View {
        let c = Calendar.current.dateComponents([.hour, .minute], from: data.now)
        let h = c.hour ?? 0, m = c.minute ?? 0
        return HStack(spacing: 0) {
            Text("\((h % 12) == 0 ? 12 : h % 12)").foregroundStyle(Lumen.text)
            Text(":").foregroundStyle(Lumen.gold)
            Text(String(format: "%02d", m)).foregroundStyle(Lumen.text)
            Text(h < 12 ? "AM" : "PM").foregroundStyle(Lumen.gold).padding(.leading, 5)
        }
        .font(Lumen.hud(24)).lineLimit(1).fixedSize()
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
        .help(data.now.formatted(date: .complete, time: .shortened))
        .onTapGesture { state.open = state.open == .calendar ? nil : .calendar }
    }

    // MARK: right: tray box + the one status button (StatusButton.qml)

    private func right(_ d: Density) -> some View {
        // Menu bar extras: all of them when there's room, otherwise the first few plus a "more" chip.
        let maxExtras = [Int.max, 4, 2][d.rawValue]
        let extras = Array(menuBar.extras.prefix(maxExtras))
        let hidden = Array(menuBar.extras.dropFirst(maxExtras))
        return HStack(spacing: 6) {
            if !menuBar.extras.isEmpty {
                HStack(spacing: 6) {
                    ForEach(extras) { e in
                        Group {
                            if let icon = e.icon { Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit) }
                            else { Image(systemName: "app") }
                        }
                        .frame(width: 18, height: 18)
                        .help(e.title)
                        .contentShape(Rectangle())
                        .onTapGesture { menuBar.click(e) }
                        .contextMenu {
                            Button("Open Menu") { menuBar.click(e) }
                            Divider()
                            Button("Quit \(NSRunningApplication(processIdentifier: e.pid)?.localizedName ?? e.title)") {
                                NSRunningApplication(processIdentifier: e.pid)?.terminate()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { menuBar.refreshExtras() }
                            }
                        }
                    }
                    if !hidden.isEmpty {
                        Text("+\(hidden.count)").font(Lumen.hud(12)).foregroundStyle(Lumen.textDim)
                            .frame(height: 18).contentShape(Rectangle())
                            .help("\(hidden.count) more")
                            .onTapGesture { moreExtrasMenu(hidden).popUp(positioning: nil, at: Self.menuPoint(), in: nil) }
                    }
                }
                .padding(.horizontal, 8).frame(height: 30)
                .background(PixelBox(fill: Lumen.panel))
            }
            statusButton(d)
        }
        .fixedSize()
    }

    /// Network, sound, focus moon, keep-awake cup, keyboard layout, the CPU/RAM mini meter and
    /// the battery, in one pixel button. Click opens the control center.
    private func statusButton(_ d: Density) -> some View {
        let online = !data.wifi.isEmpty
        let silent = data.muted || data.volume == 0
        let batColor = data.charging ? Lumen.green : data.batteryPct >= 50 ? Lumen.green : data.batteryPct >= 25 ? Lumen.gold : Lumen.red
        return HStack(spacing: d == .compact ? 6 : 8) {
            PixelSprite(rows: BarSprites.wifi, colors: ["x": online ? Lumen.text : Lumen.red]).opacity(online ? 1 : 0.6)
            HStack(spacing: 4) {
                PixelSprite(rows: silent ? BarSprites.volMuted : data.volume < 50 ? BarSprites.volLow : BarSprites.volHigh,
                            colors: ["x": Lumen.text, "r": Lumen.red])
                if d != .compact {
                    Text(data.muted ? "OFF" : "\(data.volume)").font(Lumen.hud(14))
                        .foregroundStyle(data.muted ? Lumen.textDim : Lumen.text).frame(width: 34, alignment: .leading)
                }
            }
            if data.dnd { PixelSprite(rows: BarSprites.moon, colors: ["x": Lumen.lavender]) }
            if data.caffeinated { PixelSprite(rows: BarSprites.cup, colors: ["x": Lumen.gold]) }
            if d != .compact {
                Text(Self.inputLabel(menuBar.inputSource.name)).font(Lumen.barLabel(13, bold: true)).foregroundStyle(Lumen.textDim)
            }
            if d != .compact { miniMeter }
            HStack(spacing: 4) {
                PixelSprite(rows: BarSprites.battery(data.batteryPct),
                            colors: ["x": data.lowPower ? Lumen.gold : Lumen.text, "f": data.lowPower ? Lumen.gold : batColor])
                if data.charging { PixelSprite(rows: BarSprites.bolt, colors: ["x": Lumen.gold]) }
                if d == .full { Text("\(data.batteryPct)").font(Lumen.hud(14)).foregroundStyle(Lumen.text) }
            }
            PixelSprite(rows: controlOpen ? BarSprites.caretUp : BarSprites.caretDown,
                        colors: ["x": controlOpen ? Lumen.gold : Lumen.textDim])
        }
        .padding(.horizontal, 10).frame(height: 30)
        .background(PixelBox(outline: controlOpen ? Lumen.gold : Lumen.ink,
                             fill: controlOpen ? Lumen.panelLight : hoveringStatus ? Lumen.panelHover : Lumen.panel))
        .contentShape(Rectangle())
        .onHover { hoveringStatus = $0 }
        .help("Control center · battery \(data.batteryPct)%" + (data.lowPower ? " · Low Power Mode on" : ""))
        .onTapGesture {
            state.open = controlOpen ? nil : .stats
            if state.open != nil {
                confirm = ""
                data.refreshControls(); data.refreshAI(fetch: true); data.refreshSlowStats(); data.refreshMedia()
            }
        }
    }

    /// CPU (top) and RAM (bottom), 10 segments each: green / cyan, gold from segment 5, red from 8.
    private var miniMeter: some View {
        VStack(spacing: 3) {
            ForEach(0..<2, id: \.self) { row in
                let value = Double(row == 0 ? data.cpu : data.ram) / 100
                let lit = max(1, Int((value * 10).rounded()))
                HStack(spacing: 1) {
                    ForEach(0..<10, id: \.self) { col in
                        Rectangle().fill(col >= lit ? Lumen.meterOff : col >= 8 ? Lumen.red : col >= 5 ? Lumen.gold
                                         : row == 0 ? Lumen.green : Lumen.cyan)
                            .frame(width: 4, height: 5)
                    }
                }
            }
        }
    }

    /// The menu bar extras that didn't fit, as a menu (icon + name) that opens the real item.
    private func moreExtrasMenu(_ items: [MenuBarModel.Extra]) -> NSMenu {
        let m = NSMenu()
        for e in items {
            let item = ClosureMenuItem(title: NSRunningApplication(processIdentifier: e.pid)?.localizedName ?? e.title) { menuBar.click(e) }
            if let icon = e.icon?.copy() as? NSImage { icon.size = NSSize(width: 16, height: 16); item.image = icon }
            m.addItem(item)
        }
        return m
    }

    // MARK: dropdown panels

    static let controlWidth: CGFloat = 470   // ControlCenter.qml: fixed width, height follows the content

    @ViewBuilder private var dropdown: some View {
        if let open = state.open {
            Group {
                if open == .calendar {
                    CalendarDropView(model: state.calendar)
                        .padding(.vertical, 10).padding(.horizontal, 4)
                        .frame(width: 348)
                        .background(PixelFrame())
                } else {
                    // Sized to its content like Lumen's panel; only if the screen is too short
                    // for everything does it scroll instead of clipping the power row.
                    ViewThatFits(in: .vertical) {
                        controlCenter.background(PixelFrame())
                        ScrollView(.vertical, showsIndicators: false) { controlCenter }.background(PixelFrame())
                    }
                    .frame(width: Self.controlWidth)
                }
            }
            .padding(.top, 2).padding(.trailing, open == .calendar ? 0 : 8).padding(.bottom, 8)
        }
    }

    /// Lumen control center: quick toggles, sound, now playing, network, AI usage, every system
    /// stat, keyboard layouts and power, in one panel under the status button.
    private var controlCenter: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("CONTROL").font(Lumen.hud(20)).foregroundStyle(Lumen.gold)
                Spacer()
                Text("battery \(data.batteryPct)%" + (data.charging ? " · charging" : "") + (data.lowPower ? " · low power" : ""))
                    .font(Lumen.barLabel(13)).foregroundStyle(Lumen.textDim)
            }
            tiles
            soundCard
            if let m = data.media { nowPlaying(m) }
            LumenCard(title: "NETWORK") {
                WiFiSection(wifi: state.wifi)
                Rectangle().fill(Lumen.panelLight).frame(height: 2)
                BluetoothSection(bt: state.bt)
            }
            aiCard
            systemCard
            keyboardCard
            powerRow
        }
        .padding(12)
        .frame(width: Self.controlWidth)
    }

    private var tiles: some View {
        let online = !data.wifi.isEmpty
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                LumenTile(symbol: online ? "wifi" : "wifi.slash", label: "WI-FI", state: online ? data.wifi : "offline", active: online) {
                    state.wifi.setPower(!state.wifi.powered)
                }
                LumenTile(symbol: data.dnd ? "bell.slash.fill" : "bell.fill", label: "FOCUS", state: data.dnd ? "silenced" : "off", active: data.dnd) {
                    data.toggleDND()
                }
                LumenTile(symbol: data.caffeinated ? "cup.and.saucer.fill" : "moon.zzz.fill", label: "AWAKE",
                          state: data.caffeinated ? "never sleeps" : "normal sleep", active: data.caffeinated) {
                    data.toggleCaffeinate()
                }
            }
            HStack(spacing: 6) {
                LumenTile(symbol: data.mic == 0 ? "mic.slash.fill" : "mic.fill", label: "MIC", state: data.mic == 0 ? "muted" : "on", active: data.mic != 0) {
                    data.toggleMic()
                }
                BluetoothTile(bt: state.bt)
                // Claude Switch: one click flips the CLI and desktop app between the two accounts.
                LumenTile(symbol: "arrow.left.arrow.right", label: "CLAUDE", state: data.claudeAccount,
                          active: data.claudeAccount == "company") { data.switchClaudeAccount() }
            }
            HStack(spacing: 6) {
                LumenTile(symbol: data.alertVolume == 0 ? "speaker.slash.fill" : "bell.badge.fill", label: "ALERTS",
                          state: data.alertVolume == 0 ? "sound muted" : "sound on", active: data.alertVolume > 0) { data.toggleAlertSound() }
                PrefTile(key: "showToasts", symbol: "text.bubble.fill", label: "TOASTS", on: "lumen style", off: "macOS banners")
                PrefTile(key: "showWallpaper", symbol: "sparkles", label: "WALLPAPER", on: "animated", off: "off")
            }
        }
    }

    private var soundCard: some View {
        let vol = Binding(get: { Double(data.volume) }, set: { data.volume = Int($0) })
        let mic = Binding(get: { Double(data.mic) }, set: { data.mic = Int($0) })
        return LumenCard(title: "SOUND & LIGHT") {
            HStack(spacing: 10) {
                LumenIconButton(symbol: data.muted || data.volume == 0 ? "speaker.slash.fill" : "speaker.wave.3.fill",
                                tip: "Mute output", width: 36, height: 32) { data.toggleMute() }
                BarSlider(value: vol) { data.setVolume(Int($0)) }
                Text(data.muted ? "muted" : "\(data.volume)%").font(Lumen.barLabel(13))
                    .foregroundStyle(data.muted ? Lumen.red : Lumen.text).frame(width: 46, alignment: .trailing)
            }
            HStack(spacing: 10) {
                LumenIconButton(symbol: data.mic == 0 ? "mic.slash.fill" : "mic.fill",
                                tip: "Mute microphone", width: 36, height: 32) { data.toggleMic() }
                BarSlider(value: mic) { data.setMic(Int($0)) }
                Text(data.mic == 0 ? "muted" : "\(data.mic)%").font(Lumen.barLabel(13))
                    .foregroundStyle(data.mic == 0 ? Lumen.red : Lumen.text).frame(width: 46, alignment: .trailing)
            }
            if let b = data.brightness {
                HStack(spacing: 10) {
                    LumenIconButton(symbol: b < 50 ? "sun.min.fill" : "sun.max.fill", tip: "Screen brightness", width: 36, height: 32) {
                        data.setBrightness(b > 50 ? 50 : 100)
                    }
                    BarSlider(value: Binding(get: { Double(data.brightness ?? 0) }, set: { data.setBrightness(Int($0)) })) { data.setBrightness(Int($0)) }
                    Text("\(b)%").font(Lumen.barLabel(13)).foregroundStyle(Lumen.text).frame(width: 46, alignment: .trailing)
                }
            }
            if let k = data.keyLight {
                HStack(spacing: 10) {
                    LumenIconButton(symbol: k == 0 ? "keyboard" : "keyboard.fill", tip: "Keyboard light on / off", width: 36, height: 32) {
                        data.setKeyLight(k == 0 ? 50 : 0)
                    }
                    BarSlider(value: Binding(get: { Double(data.keyLight ?? 0) }, set: { data.setKeyLight(Int($0)) })) { data.setKeyLight(Int($0)) }
                    Text(k == 0 ? "off" : "\(k)%").font(Lumen.barLabel(13))
                        .foregroundStyle(k == 0 ? Lumen.textDim : Lumen.text).frame(width: 46, alignment: .trailing)
                }
            }
        }
    }

    private func nowPlaying(_ m: MediaInfo) -> some View {
        LumenCard(title: "NOW PLAYING") {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(m.title).font(Lumen.barLabel(14, bold: true)).foregroundStyle(Lumen.text).lineLimit(1)
                    Text(m.artist).font(Lumen.barLabel(12)).foregroundStyle(Lumen.textDim).lineLimit(1)
                }
                Spacer(minLength: 4)
                LumenIconButton(symbol: "backward.fill", tip: "Previous", width: 38, height: 34) { data.mediaCommand("previous-track") }
                LumenIconButton(symbol: m.playing ? "pause.fill" : "play.fill", tip: "Play / pause", width: 38, height: 34) { data.mediaCommand("toggle-play-pause") }
                LumenIconButton(symbol: "forward.fill", tip: "Next", width: 38, height: 34) { data.mediaCommand("next-track") }
            }
        }
    }

    private var aiCard: some View {
        LumenCard(title: "AI USAGE", summary: data.ai.map { "\($0.title.split(separator: " ").first ?? "") 5h \(Int($0.fiveHour.pct ?? 0))% · wk \(Int($0.weekly.pct ?? 0))%" }.joined(separator: "   ")) {
            if data.ai.isEmpty {
                Text("No usage data yet").font(Lumen.barLabel(13)).foregroundStyle(Lumen.textDim)
            }
            ForEach(data.ai) { a in
                HStack(spacing: 8) {
                    if let i = AppIcon.bundleIcon(a.id == "codex" ? "com.openai.codex" : "com.anthropic.claudefordesktop") {
                        Image(nsImage: i).resizable().frame(width: 16, height: 16)
                    }
                    Text(a.title).font(Lumen.font(15, bold: true)).foregroundStyle(Lumen.text)
                    Spacer(minLength: 4)
                    Text(Self.freshness(a)).font(Lumen.barLabel(11))
                        .foregroundStyle(Self.isStale(a) ? Lumen.red : a.live ? Lumen.green : Lumen.textDim)
                    Spacer()
                }
                LumenStatRow(name: "5H", pct: a.fiveHour.pct ?? 0, detail: usage(a.fiveHour))
                LumenStatRow(name: "WEEK", pct: a.weekly.pct ?? 0, detail: usage(a.weekly))
                ForEach(a.extra, id: \.self) { e in LumenStatRow(name: "RESET", detail: e) }
            }
            HStack(spacing: 8) {
                Text("updated " + (data.aiUpdated.map { $0.formatted(date: .omitted, time: .shortened) } ?? "--"))
                    .font(Lumen.barLabel(12)).foregroundStyle(Lumen.textDim)
                Spacer()
                LumenChip(text: "REFRESH") { data.refreshAI(fetch: true, force: true) }
            }
        }
    }

    /// "live · 20s ago" / "4m ago" / "old · 1d ago" so stale numbers are never mistaken for current ones.
    static func isStale(_ a: AIAccount) -> Bool { a.updated.map { Date().timeIntervalSince($0) > 1800 } ?? true }
    static func freshness(_ a: AIAccount) -> String {
        guard let u = a.updated else { return "no data" }
        let s = Int(Date().timeIntervalSince(u))
        let ago = s < 60 ? "just now" : s < 3600 ? "\(s / 60)m ago" : s < 86400 ? "\(s / 3600)h ago" : "\(s / 86400)d ago"
        return isStale(a) ? "old · \(ago)" : a.live ? "live · \(ago)" : ago
    }

    private func usage(_ m: UsageMeter) -> String {
        (m.pct.map { "\(Int($0))%" } ?? "--") + (m.reset.map { "  " + BarData.left($0) } ?? "")
    }

    private var systemCard: some View {
        LumenCard(title: "SYSTEM", summary: "cpu \(data.cpu)% · ram \(data.ram)% · \(data.diskFree) free") {
            LumenStatRow(name: "CPU", pct: Double(data.cpu), detail: "\(data.cpu)%  \(data.temp)")
                .contentShape(Rectangle())
                .onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")); state.open = nil }
            LumenStatRow(name: "RAM", pct: Double(data.ram), detail: "\(data.ram)%")
            LumenStatRow(name: "DISK", detail: "\(data.diskFree) free")
            LumenStatRow(name: "POWER", detail: "\(data.charger)  \(data.powerDraw)")
        }
    }

    private var keyboardCard: some View {
        LumenCard(title: "KEYBOARD", summary: menuBar.inputSource.name) {
            HStack(spacing: 6) {
                ForEach(InputSources.enabled()) { src in
                    LumenChip(text: Self.inputLabel(src.name) + "  " + src.name, selected: src.id == menuBar.inputSource.id) {
                        TISSelectInputSource(src.ref); menuBar.inputSource = InputSources.current()
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Settings, Activity Monitor, Notification Center, then lock and the power actions
    /// (sleep / log out / restart / shut down ask for a second click).
    private var powerRow: some View {
        HStack(spacing: 8) {
            LumenIconButton(symbol: "gearshape.fill", tip: "System Settings") {
                state.open = nil
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
            }
            LumenIconButton(symbol: "waveform.path.ecg", tip: "Activity Monitor") {
                state.open = nil
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
            }
            LumenIconButton(symbol: "bell.fill", tip: menuBar.trusted ? "Notification Center" : "Allow Accessibility to open Notification Center") {
                state.open = nil
                if menuBar.trusted { menuBar.openNotificationCenter() } else { menuBar.requestTrust() }
            }
            Spacer(minLength: 0)
            if !confirm.isEmpty { Text("click again").font(Lumen.barLabel(12)).foregroundStyle(Lumen.red) }
            LumenIconButton(symbol: "lock.fill", tip: "Lock") {
                state.open = nil
                bg { sh("osascript -e 'tell application \"System Events\" to keystroke \"q\" using {control down, command down}'") }
            }
            LumenIconButton(symbol: "moon.fill", tip: "Sleep", warn: confirm == "sleep") { power("sleep", "pmset sleepnow") }
            LumenIconButton(symbol: "rectangle.portrait.and.arrow.right", tip: "Log out", warn: confirm == "logout") {
                power("logout", "osascript -e 'tell application \"System Events\" to log out'")
            }
            LumenIconButton(symbol: "arrow.clockwise", tip: "Restart", warn: confirm == "reboot") {
                power("reboot", "osascript -e 'tell application \"System Events\" to restart'")
            }
            LumenIconButton(symbol: "power", tip: "Shut down", warn: confirm == "shutdown") {
                power("shutdown", "osascript -e 'tell application \"System Events\" to shut down'")
            }
        }
    }

    private func power(_ action: String, _ cmd: String) {
        if confirm != action { confirm = action; return }
        confirm = ""
        state.open = nil
        bg { sh(cmd) }
    }

    private func open(_ s: String) {
        if let u = URL(string: s) { NSWorkspace.shared.open(u) }
        state.open = nil
    }

    /// Long app names are cut by hand: the bar's pieces are fixed-size so ViewThatFits can measure them.
    static func clip(_ t: String, _ n: Int) -> String { t.count > n ? String(t.prefix(n - 1)) + "…" : t }

    static func short(_ t: String) -> String {
        var s = t.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if s.isEmpty { s = t }
        return s.count > 18 ? String(s.prefix(17)) + "…" : s
    }
}

// MARK: controller

final class TopBarController {
    let data = BarData()
    let menuBar = MenuBarModel()
    let state = TopBarState()
    let settings: Settings
    var panels: [FloatingPanel] = []   // one bar per screen
    var panelDisplays: [UInt32] = []   // the screen each bar sits on
    var dropPanel: FloatingPanel?      // shared; moved to the screen whose bar was clicked
    private var bag = Set<AnyCancellable>()
    private var clickMonitor: Any?
    private let barHeight: CGFloat = 48
    private var meterTimer: Timer?

    init(settings: Settings) {
        self.settings = settings
        settings.$showTopBar.sink { [weak self] _ in main { self?.reposition() } }.store(in: &bag)
        // The bar window never changes size; dropdowns fade in their own window below it.
        // A full-screen app on a screen hides that screen's bar; leaving full screen brings it back.
        data.$spaces.map { spaces in Set(spaces.filter { $0.visible && $0.fullscreen }.map(\.display)) }
            .removeDuplicates().dropFirst().sink { [weak self] _ in main { self?.reassertBar() } }.store(in: &bag)
        state.$open.removeDuplicates().sink { [weak self] open in
            guard let self else { return }
            if let open { self.placeDropdown(open) }
            self.showDropdown(open != nil)
            self.data.setLive(open == .calendar ? nil : open.map { _ in .stats })
            self.watchClicks(open != nil)
        }.store(in: &bag)
        // Re-assert the bar right away on the events that knock it back, instead of polling fast.
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.reassertBar() }
        // After sleep/wake, display changes or a yabai restart the bar window can end up on top but
        // dead to clicks (seen twice). Re-raising doesn't cure that; a fresh window does.
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.rebuildSoon() }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.rebuildSoon() }
        // yabairc posts this on (re)start: notifyutil -p com.eric.notchdock.rebuild
        notify_register_dispatch("com.eric.notchdock.rebuild", &rebuildToken, .main) { [weak self] _ in self?.rebuildSoon() }
        // Toggle the control center from a script or hotkey: notifyutil -p com.eric.notchdock.controlcenter
        notify_register_dispatch("com.eric.notchdock.controlcenter", &controlToken, .main) { [weak self] _ in
            guard let self else { return }
            let open = self.state.open != nil && self.state.open != .calendar
            self.state.open = open ? nil : .stats
            if !open { self.data.refreshControls(); self.data.refreshSlowStats(); self.data.refreshMedia() }
        }
    }

    /// Close an open dropdown when clicking anywhere else. The global monitor only exists
    /// while a dropdown is open, so ordinary clicks don't wake NotchDock.
    private func watchClicks(_ on: Bool) {
        if on, clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                main { self?.state.open = nil }
            }
        } else if !on, let m = clickMonitor {
            NSEvent.removeMonitor(m)
            clickMonitor = nil
        }
    }

    private var rebuildWork: DispatchWorkItem?
    private var rebuildToken: Int32 = NOTIFY_TOKEN_INVALID
    private var controlToken: Int32 = NOTIFY_TOKEN_INVALID
    /// Recreate the bar and dropdown windows, debounced so a burst of wake/screen events rebuilds once.
    private func rebuildSoon() {
        rebuildWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.state.open = nil; self?.reposition() }
        rebuildWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: w)
    }

    private static let barLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)

    private func reassertBar() {
        // A screen came or went without a screen-change event reaching us: rebuild instead.
        if panels.count != NSScreen.screens.count { rebuildSoon(); return }
        for p in panels + [dropPanel].compactMap({ $0 }) where p.level != Self.barLevel { p.level = Self.barLevel }
        for (bar, id) in zip(panels, panelDisplays) {
            if bar.ignoresMouseEvents { bar.ignoresMouseEvents = false }
            if data.fullScreenDisplays.contains(id) {   // a full-screen app owns that screen
                if bar.isVisible { bar.orderOut(nil); state.open = nil }
                continue
            }
            if !bar.isVisible || !bar.isOnActiveSpace { bar.orderFrontRegardless() }
        }
    }

    /// Put the dropdown window under the bar on the screen the pointer is on: the control center
    /// under the right end (below the status button), the calendar under the clock. The window is
    /// a fixed, mostly transparent area as tall as the screen allows; the panel inside sizes
    /// itself to its content (like Lumen's control center) and only scrolls if the screen is too short.
    private func placeDropdown(_ open: Dropdown? = nil) {
        guard let drop = dropPanel else { return }
        let m = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(m, $0.frame, false) }) ?? NSScreen.screens.first else { return }
        let f = screen.frame, w = drop.frame.width
        let h = max(300, f.height - Self.stripBottom - 10)
        var x = f.maxX - w
        if (open ?? state.open) == .calendar {
            let geo = NotchGeometry.of(screen)
            let centre = geo.hasNotch ? f.midX + geo.notchWidth / 2 + 90 : f.midX
            x = min(f.maxX - w, max(f.minX, centre - w / 2))
        }
        let frame = NSRect(x: x, y: f.maxY - Self.stripBottom - h, width: w, height: h)
        if drop.frame != frame { drop.setFrame(frame, display: true) }
    }

    /// The visible strip (36 pt) plus its 4 pt pixel border: where dropdowns start.
    private static let stripBottom: CGFloat = TopBarView.stripHeight + 4

    private func showDropdown(_ show: Bool) {
        guard let p = dropPanel else { return }
        if show {
            p.alphaValue = 0
            p.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = show ? 0.18 : 0.14
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)   // fast start, soft landing
            p.animator().alphaValue = show ? 1 : 0
        }, completionHandler: { [weak self] in
            if !show, self?.state.open == nil { p.orderOut(nil) }
        })
    }

    private var guardTimer: Timer?

    func reposition() {
        panels.forEach { $0.orderOut(nil) }; panels = []; panelDisplays = []
        dropPanel?.orderOut(nil); dropPanel = nil
        guardTimer?.invalidate(); guardTimer = nil
        meterTimer?.invalidate(); meterTimer = nil
        guard settings.showTopBar, !NSScreen.screens.isEmpty else { return }
        // One bar on every screen (the macOS menu bar is hidden on all of them by yabai).
        for screen in NSScreen.screens {
            let geo = NotchGeometry.of(screen)
            let f = screen.frame
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let bar = FloatingPanel(rect: NSRect(x: f.minX, y: f.maxY - barHeight, width: f.width, height: barHeight), level: Self.barLevel, inFullScreen: false)
            let view = TopBarView(data: data, menuBar: menuBar, state: state,
                                  notchGap: geo.hasNotch ? geo.notchWidth : 0, displayID: id)
            let host = FirstClickHostingView(rootView: view)
            host.onScroll = { view.stepSpace($0) }   // scroll on the bar: previous / next workspace
            bar.contentView = host
            if !data.fullScreenDisplays.contains(id) { bar.orderFrontRegardless() }
            panels.append(bar); panelDisplays.append(id)
        }
        data.refreshSpaces()   // display layout may have changed which spaces sit where
        // Watchdog: yabai restarts, space switches or sleep can push the bar behind the
        // (invisible) macOS menu bar or make it stop taking clicks. Space switches and wake
        // re-assert immediately (see init); this slow timer only catches the rest.
        let t = Timer(timeInterval: 6, repeats: true) { [weak self] _ in self?.reassertBar() }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        guardTimer = t
        // The status button's CPU/RAM mini meter: two cheap mach calls every 15 s (5 s tolerance so
        // macOS can coalesce the wake-up; run-loop timers don't fire during sleep). The fast 3 s
        // sampling still only runs while the control center is open (BarData.setLive).
        data.refreshStats()
        let mt = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.data.refreshStats() }
        mt.tolerance = 5
        RunLoop.main.add(mt, forMode: .common)
        meterTimer = mt

        // Fixed-size, mostly transparent window under the bar's right end; content is top-aligned.
        let w: CGFloat = TopBarView.controlWidth + 24, h: CGFloat = 820
        let drop = FloatingPanel(rect: NSRect(x: 0, y: 0, width: w, height: h), level: Self.barLevel, inFullScreen: false)
        drop.contentView = FirstClickHostingView(rootView: TopBarView(data: data, menuBar: menuBar, state: state,
                                                                      notchGap: 0, dropdownOnly: true))
        dropPanel = drop
        placeDropdown()
        if state.open != nil { showDropdown(true) }
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] { var seen = Set<Element>(); return filter { seen.insert($0).inserted } }
}

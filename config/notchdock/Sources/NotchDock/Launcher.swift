import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

// MARK: model

struct LaunchItem: Identifiable {
    enum Kind: String { case app = "Application", command = "Command", file = "File", folder = "Folder", clipboard = "Clipboard", calc = "Calculator", web = "Search", window = "Window", setting = "Settings" }
    var id: String { kind.rawValue + "|" + title + "|" + subtitle }
    let title: String
    var subtitle = ""
    let kind: Kind
    var icon: NSImage?
    var symbol: String = "circle"
    var color: Color = Mocha.text
    var url: URL? = nil
    let run: () -> Void
}

/// Remembers recently copied text (polls the pasteboard, like most clipboard managers).
final class ClipboardHistory {
    private(set) var items: [String] = []
    private var lastChange = NSPasteboard.general.changeCount
    private var timer: Timer?
    init() {
        items = UserDefaults.standard.stringArray(forKey: "clipHistory") ?? []
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        t.tolerance = 0.5   // lets macOS batch this with other wake-ups
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChange else { return }
        lastChange = pb.changeCount
        // Skip content marked secret by password managers.
        if pb.types?.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) == true { return }
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        items.removeAll { $0 == s }
        items.insert(s, at: 0)
        if items.count > 100 { items.removeLast(items.count - 100) }
        UserDefaults.standard.set(items, forKey: "clipHistory")
    }
    func clear() { items = []; UserDefaults.standard.set(items, forKey: "clipHistory") }
}

final class LauncherModel: ObservableObject {
    @Published var query = "" { didSet { if query != oldValue { search() } } }
    @Published var results: [LaunchItem] = []
    @Published var selected = 0
    var close: () -> Void = {}

    private var apps: [(name: String, url: URL)] = []
    private var launchCounts: [String: Int] = UserDefaults.standard.dictionary(forKey: "launchCounts") as? [String: Int] ?? [:]
    let clipboard = ClipboardHistory()
    private var fileQuery: Process?
    private var fileResults: [URL] = []

    init() { reloadApps() }

    /// Finds the installed apps off the main thread (the Spotlight query alone takes a few hundred
    /// ms), then warms the icon cache a few icons per run-loop turn, so opening the launcher never
    /// waits for either.
    func reloadApps() {
        guard !reloading else { return }
        reloading = true
        bg {
            let fm = FileManager.default
            var found: [(String, URL)] = []
            let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                         "/Applications/Utilities", NSHomeDirectory() + "/Applications"]
            for root in roots {
                for name in (try? fm.contentsOfDirectory(atPath: root)) ?? [] where name.hasSuffix(".app") {
                    found.append((String(name.dropLast(4)), URL(fileURLWithPath: root).appendingPathComponent(name)))
                }
            }
            // Apps elsewhere (Homebrew casks in subfolders, Setapp, ~/Applications/Chrome Apps…) via Spotlight.
            let extra = sh("mdfind 'kMDItemContentType == com.apple.application-bundle' 2>/dev/null")
            for line in extra.split(separator: "\n") {
                let u = URL(fileURLWithPath: String(line))
                let p = u.path
                if p.contains("/Library/") || p.contains(".app/") || p.hasPrefix("/System/Library") { continue }
                found.append((u.deletingPathExtension().lastPathComponent, u))
            }
            var seen = Set<String>()
            let list = found.filter { seen.insert($0.0.lowercased()).inserted }.map { (name: $0.0, url: $0.1) }
            main {
                self.reloading = false
                let changed = list.map(\.url) != self.apps.map(\.url)
                self.apps = list
                if changed || self.grid.isEmpty { self.warmIcons(Array(list.map(\.url.path))) }
            }
        }
    }
    private var reloading = false

    /// The launcher's opening grid, built once and reused: every app, most launched first.
    private var grid: [LaunchItem] = []
    private func rebuildGrid() {
        let all = apps.sorted {
            let a = launchCounts[$0.name] ?? 0, b = launchCounts[$1.name] ?? 0
            return a != b ? a > b : $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        grid = all.map(appItem)
        if query.isEmpty { results = grid }
    }

    private func warmIcons(_ paths: [String]) {
        guard !paths.isEmpty else { rebuildGrid(); return }
        for p in paths.prefix(8) { let i = Icons.get(p); _ = PixelIcons.chunky(i, key: "app|" + p, px: 28) }
        let rest = Array(paths.dropFirst(8))
        DispatchQueue.main.async { [weak self] in self?.warmIcons(rest) }
    }

    // MARK: search

    @Published var shown = false
    @Published var toast: String?

    /// ⌘C on a file/folder/app row copies the item itself (paste it in Finder, Mail, chats…).
    func copySelected() -> Bool {
        guard results.indices.contains(selected), let u = results[selected].url else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([u as NSURL])
        pb.setString(u.path, forType: .string)
        withAnimation(.easeOut(duration: 0.15)) { toast = "Copied “\(u.lastPathComponent)”" }
        let t = toast
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { if self.toast == t { withAnimation { self.toast = nil } } }
        return true
    }

    func search() {
        selected = 0
        let q = query.trimmingCharacters(in: .whitespaces)
        var out: [LaunchItem] = []

        // Prefixes switch modes, like Raycast's dedicated commands.
        if q.hasPrefix("clip") || q.hasPrefix("cb ") {
            let rest = q.drop { $0 != " " }.trimmingCharacters(in: .whitespaces).lowercased()
            out = clipboard.items.filter { rest.isEmpty || $0.lowercased().contains(rest) }.prefix(30).map(clipItem)
            if out.isEmpty { out = [LaunchItem(title: "Clipboard history is empty", kind: .clipboard, symbol: "doc.on.clipboard", run: {})] }
            results = out; return
        }
        let raw = query.drop { $0 == " " }
        if raw.hasPrefix("f ") || raw.hasPrefix("file ") {
            let rest = String(raw.drop { $0 != " " }).trimmingCharacters(in: .whitespaces)
            findFiles(rest)
            results = rest.count < 2
                ? [LaunchItem(title: "Type a file name…", subtitle: "Searches your home folder", kind: .file, symbol: "doc.text.magnifyingglass", color: Mocha.yellow, run: {})]
                : [LaunchItem(title: "Searching…", kind: .file, symbol: "hourglass", color: Mocha.overlay0, run: {})]
            return
        }

        if q.isEmpty {
            // Lumen's launcher opens on the full app grid (cached: see rebuildGrid).
            if grid.isEmpty { rebuildGrid() }
            results = grid; return
        }

        if let v = Calc.evaluate(q) {
            let text = Calc.format(v)
            out.append(LaunchItem(title: text, subtitle: "\(q) =  ·  Enter to copy", kind: .calc, symbol: "equal.square.fill", color: Mocha.peach) {
                NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string)
            })
        }

        let scoredApps = apps.compactMap { a -> (Int, LaunchItem)? in
            guard let s = Fuzzy.score(q, a.name) else { return nil }
            return (s + min(launchCounts[a.name] ?? 0, 20) * 3, appItem(a))
        }
        let scoredCmds = commands().compactMap { c -> (Int, LaunchItem)? in
            guard let s = Fuzzy.score(q, c.title) else { return nil }
            return (s - 5, c)
        }
        let scoredSettings = SettingsPanes.all.compactMap { p -> (Int, LaunchItem)? in
            let s = Fuzzy.score(q, p.title) ?? (p.keywords.localizedCaseInsensitiveContains(q) && q.count >= 3 ? 20 : nil)
            guard let s else { return nil }
            return (s - 8, LaunchItem(title: p.title, subtitle: "System Settings", kind: .setting, symbol: p.symbol, color: Mocha.blue) {
                SettingsPanes.open(p.id) })
        }
        out += (scoredApps + scoredCmds + scoredSettings).sorted { $0.0 > $1.0 }.prefix(10).map(\.1)

        if q.count >= 2 {
            let clips = clipboard.items.filter { $0.localizedCaseInsensitiveContains(q) }.prefix(2).map(clipItem)
            out += clips
        }
        baseResults = out
        baseQuery = query
        // Files and folders are searched automatically and slot in under apps/commands.
        if q.count >= 2 { findFiles(q) } else { fileToken += 1 }
        out.append(webItem(q))
        results = out
    }

    private var baseResults: [LaunchItem] = []
    private var baseQuery = ""

    /// Ranks fd hits: exact name, then name prefix, then word match; folders and shallow paths first.
    private func rankFiles(_ urls: [URL], _ q: String) -> [URL] {
        let ql = q.lowercased()
        func score(_ u: URL) -> Int {
            let name = u.lastPathComponent.lowercased()
            let base = u.deletingPathExtension().lastPathComponent.lowercased()
            var s = 0
            if base == ql || name == ql { s += 100 } else if name.hasPrefix(ql) { s += 60 }
            else if name.contains(" " + ql) || name.contains("-" + ql) || name.contains("_" + ql) { s += 35 }
            if u.hasDirectoryPath { s += 15 }
            s -= u.pathComponents.count * 3
            let p = u.path
            for good in ["/Desktop/", "/Documents/", "/Downloads/", "/code/"] where p.contains(good) { s += 10 }
            return s
        }
        return urls.sorted { score($0) > score($1) }
    }

    private func appItem(_ a: (name: String, url: URL)) -> LaunchItem {
        LaunchItem(title: a.name, subtitle: a.url.deletingLastPathComponent().path, kind: .app,
                   icon: Icons.get(a.url.path), url: a.url) { [weak self] in
            self?.launchCounts[a.name, default: 0] += 1
            UserDefaults.standard.set(self?.launchCounts, forKey: "launchCounts")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.rebuildGrid() }   // new order for next time
            NSWorkspace.shared.openApplication(at: a.url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func clipItem(_ s: String) -> LaunchItem {
        let one = s.replacingOccurrences(of: "\n", with: " ⏎ ")
        return LaunchItem(title: String(one.prefix(80)), subtitle: "\(s.count) characters  ·  Enter to copy",
                          kind: .clipboard, symbol: "doc.on.clipboard", color: Mocha.teal) {
            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string)
        }
    }

    private func fileItem(_ u: URL) -> LaunchItem {
        LaunchItem(title: u.lastPathComponent, subtitle: u.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~"),
                   kind: u.hasDirectoryPath ? .folder : .file, icon: Icons.get(u.path), url: u) { NSWorkspace.shared.open(u) }
    }

    private func webItem(_ q: String) -> LaunchItem {
        LaunchItem(title: "Search Google for “\(q)”", kind: .web, symbol: "magnifyingglass", color: Mocha.blue) {
            var c = URLComponents(string: "https://www.google.com/search")!
            c.queryItems = [URLQueryItem(name: "q", value: q)]
            if let u = c.url { NSWorkspace.shared.open(u) }
        }
    }

    /// Live search of the home folder with fd (Spotlight's index can be stale). Runs off the
    /// main thread, debounced, and only the latest query's results are shown.
    private var fileToken = 0
    private func findFiles(_ q: String) {
        fileToken += 1
        let token = fileToken
        guard q.count >= 2 else { fileResults = []; return }
        let auto = !(query.hasPrefix("f ") || query.hasPrefix("file "))
        DispatchQueue.main.asyncAfter(deadline: .now() + (auto ? 0.22 : 0.15)) { [weak self] in
            guard let self, token == self.fileToken else { return }
            bg {
                let fd = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/fd") ? "/opt/homebrew/bin/fd" : "fd"
                let ex = ["Library", "node_modules", ".git", ".build", ".cache", ".Trash", "DerivedData", ".venv", "venv", "__pycache__", ".npm", ".cargo", ".rustup", "Pods"]
                    .map { "--exclude '\($0)'" }.joined(separator: " ")
                let cmd = "\(fd) --ignore-case --max-results 300 \(ex) "
                    + "--fixed-strings \(self.shellQuote(q)) ~ 2>/dev/null"
                    + " || mdfind -onlyin ~ -name \(self.shellQuote(q)) 2>/dev/null | head -40"
                let found = self.rankFiles(sh(cmd).split(separator: "\n").map { URL(fileURLWithPath: String($0)) }, q)
                main {
                    guard token == self.fileToken else { return }
                    self.fileResults = found
                    if self.query.hasPrefix("f ") || self.query.hasPrefix("file ") {
                        self.results = found.isEmpty
                            ? [LaunchItem(title: "No files match “\(q)”", kind: .file, symbol: "doc.questionmark", run: {})]
                            : found.map(self.fileItem)
                        self.selected = 0
                    } else if self.query == self.baseQuery, !found.isEmpty {
                        // Auto mode: keep the user's selection, add files before the web search row.
                        let files = found.prefix(8).map(self.fileItem)
                        self.results = self.baseResults + files + [self.webItem(q)]
                    }
                }
            }
        }
    }

    private func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: built-in commands

    static var topBar: TopBarController? { (NSApp.delegate as? AppDelegate)?.topBar }

    func commands() -> [LaunchItem] {
        func cmd(_ t: String, _ sub: String, _ sym: String, _ c: Color, _ kind: LaunchItem.Kind = .command, _ f: @escaping () -> Void) -> LaunchItem {
            LaunchItem(title: t, subtitle: sub, kind: kind, symbol: sym, color: c, run: f)
        }
        let y = { (args: String) in bg { sh("yabai -m \(args)") } }
        return [
            cmd("Clipboard History", "Type “clip” to search copied text", "doc.on.clipboard", Mocha.teal) { [weak self] in
                main { self?.query = "clip " } },
            cmd("Search Files", "Type “f ” and a name", "doc.text.magnifyingglass", Mocha.yellow) { [weak self] in
                main { self?.query = "f " } },
            cmd("Toggle Fullscreen Window", "yabai", "arrow.up.left.and.arrow.down.right", Mocha.mauve, .window) { y("window --toggle zoom-fullscreen") },
            cmd("Float / Tile Window", "yabai", "square.on.square", Mocha.mauve, .window) { y("window --toggle float") },
            cmd("Balance Windows", "yabai", "rectangle.split.3x1", Mocha.mauve, .window) { y("space --balance") },
            cmd("Rotate Layout", "yabai", "rotate.right", Mocha.mauve, .window) { y("space --rotate 90") },
            cmd("Toggle Dark Mode", "System appearance", "circle.lefthalf.filled", Mocha.lavender) {
                bg { sh("osascript -e 'tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode'") } },
            cmd("Lock Screen", "", "lock.fill", Mocha.red) {
                bg { sh("osascript -e 'tell application \"System Events\" to keystroke \"q\" using {control down, command down}'") } },
            cmd("Sleep", "", "moon.fill", Mocha.blue) { bg { sh("pmset sleepnow") } },
            cmd("Toggle Mute", "", "speaker.slash.fill", Mocha.peach) {
                bg { sh("osascript -e 'set volume output muted (not output muted of (get volume settings))'") } },
            cmd("Open Downloads", "", "arrow.down.circle.fill", Mocha.green) { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")) },
            cmd("Show Desktop", "", "menubar.dock.rectangle", Mocha.subtext) { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/Desktop")) },
            cmd("Clear Clipboard History", "", "trash", Mocha.red) { [weak self] in self?.clipboard.clear() },
            cmd("Restart Top Bar & Dock", "NotchDock", "arrow.clockwise", Mocha.mauve) {
                bg { sh("launchctl kickstart -k gui/$(id -u)/com.eric.notchdock") } },
            cmd("Restart", "System", "restart", Mocha.red) {
                bg { sh("osascript -e 'tell application \"System Events\" to restart'") } },
            cmd("Shut Down", "System", "power", Mocha.red) {
                bg { sh("osascript -e 'tell application \"System Events\" to shut down'") } },
            cmd("Log Out", "System", "rectangle.portrait.and.arrow.right", Mocha.red) {
                bg { sh("osascript -e 'tell application \"System Events\" to log out'") } },
            cmd("Sleep Displays", "Turn screens off", "display", Mocha.blue) { bg { sh("pmset displaysleepnow") } },
            cmd("Start Screen Saver", "", "sparkles.tv", Mocha.blue) { bg { sh("open -a ScreenSaverEngine") } },
            cmd("Empty Trash", "Permanently delete Trash", "trash.fill", Mocha.red) {
                bg { sh("osascript -e 'tell application \"Finder\" to empty trash'") } },
            cmd("Open Trash", "", "trash", Mocha.subtext) { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) },
            cmd("Eject All Disks", "External drives and disk images", "eject.fill", Mocha.yellow) {
                bg { sh("osascript -e 'tell application \"Finder\" to eject (every disk whose ejectable is true)'") } },
            cmd("Toggle Wi-Fi", "Network", "wifi", Mocha.blue) { if let w = Self.topBar?.state.wifi { w.setPower(!w.powered) } },
            cmd("Toggle Bluetooth", "Network", "dot.radiowaves.left.and.right", Mocha.blue) { if let b = Self.topBar?.state.bt { b.setPower(!b.powered) } },
            cmd("Toggle Do Not Disturb", "Focus", "moon.circle", Mocha.mauve) { Self.topBar?.data.toggleDND() },
            cmd("Toggle Caffeinate", "Keep Mac awake", "cup.and.saucer.fill", Mocha.peach) { Self.topBar?.data.toggleCaffeinate() },
            cmd("Toggle Microphone", "Mute / unmute input", "mic.slash", Mocha.peach) { Self.topBar?.data.toggleMic() },
            cmd("Quit Frontmost App", "", "xmark.app", Mocha.red) {
                NSWorkspace.shared.frontmostApplication?.terminate() },
        ]
    }

    func runSelected() {
        guard results.indices.contains(selected) else { return }
        let item = results[selected]
        let keepsOpen = item.title == "Clipboard History" || item.title == "Search Files"
        item.run()
        if !keepsOpen { close() }
    }
}

// MARK: helpers

enum Fuzzy {
    /// Higher is better; nil means no match. Prefix > word-start > substring > subsequence.
    static func score(_ q: String, _ s: String) -> Int? {
        let q = q.lowercased(), t = s.lowercased()
        if t == q { return 1000 }
        if t.hasPrefix(q) { return 800 - t.count }
        let words = t.split(whereSeparator: { " -_.".contains($0) })
        if words.contains(where: { $0.hasPrefix(q) }) { return 600 - t.count }
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(q) { return 550 }
        if t.contains(q) { return 400 - t.count }
        var i = t.startIndex
        for c in q {
            guard let f = t[i...].firstIndex(of: c) else { return nil }
            i = t.index(after: f)
        }
        return 100 - t.count
    }
}

enum Calc {
    /// Evaluates plain arithmetic safely (digits, operators, parentheses only).
    static func evaluate(_ s: String) -> Double? {
        let expr = s.replacingOccurrences(of: "x", with: "*").replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/").replacingOccurrences(of: ",", with: "")
        guard expr.rangeOfCharacter(from: CharacterSet(charactersIn: "0123456789")) != nil,
              expr.rangeOfCharacter(from: CharacterSet(charactersIn: "+-*/%^()")) != nil,
              expr.allSatisfy({ "0123456789.+-*/%^() ".contains($0) }) else { return nil }
        var p = Parser(Array(expr.filter { $0 != " " }))
        guard let v = p.expr(), p.i == p.c.count, v.isFinite else { return nil }
        return v
    }
    static func format(_ v: Double) -> String {
        if v == v.rounded(), abs(v) < 1e15 { return String(format: "%.0f", v) }
        return String(format: "%.10g", v)
    }
    private struct Parser {
        let c: [Character]; var i = 0
        init(_ c: [Character]) { self.c = c }
        mutating func peek() -> Character? { i < c.count ? c[i] : nil }
        mutating func expr() -> Double? {
            guard var v = term() else { return nil }
            while let o = peek(), o == "+" || o == "-" { i += 1; guard let r = term() else { return nil }; v = o == "+" ? v + r : v - r }
            return v
        }
        mutating func term() -> Double? {
            guard var v = power() else { return nil }
            while let o = peek(), "*/%".contains(o) {
                i += 1; guard let r = power() else { return nil }
                v = o == "*" ? v * r : o == "/" ? v / r : v.truncatingRemainder(dividingBy: r)
            }
            return v
        }
        mutating func power() -> Double? {
            guard let b = unary() else { return nil }
            if peek() == "^" { i += 1; guard let e = power() else { return nil }; return pow(b, e) }
            return b
        }
        mutating func unary() -> Double? {
            if peek() == "-" { i += 1; return unary().map { -$0 } }
            if peek() == "(" { i += 1; let v = expr(); guard peek() == ")" else { return nil }; i += 1; return v }
            let s = i
            while let ch = peek(), ch.isNumber || ch == "." { i += 1 }
            return Double(String(c[s..<i]))
        }
    }
}

// MARK: view

/// Lumen launcher (Launcher.qml): a centred search overlay. With an empty query it shows the
/// results as a 6-column grid of chunky icons; typing switches to a list with category labels.
struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    @FocusState private var focused: Bool
    static let columns = 6
    private var grid: Bool { model.query.isEmpty }

    var body: some View {
        VStack(spacing: 12) {
            // ---- search field ----
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .bold)).foregroundStyle(Lumen.textDim)
                TextField("", text: $model.query, prompt: Text("Search apps, files, settings, math…").foregroundStyle(Lumen.textDim.opacity(0.7)))
                    .textFieldStyle(.plain)
                    .font(Lumen.font(22))
                    .foregroundStyle(Lumen.text)
                    .tint(Lumen.gold)
                    .focused($focused)
                    .onSubmit { model.runSelected() }
            }
            .padding(.horizontal, 16).frame(height: 56)
            .background(Rectangle().fill(Lumen.ink))
            .overlay(Rectangle().strokeBorder(focused ? Lumen.gold : Lumen.lavender, lineWidth: 3))

            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if model.results.isEmpty {
                            Text("No results").font(Lumen.font(14)).foregroundStyle(Lumen.textDim).padding(.top, 150)
                        } else if grid {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: Self.columns), spacing: 0) {
                                ForEach(Array(model.results.enumerated()), id: \.offset) { i, item in
                                    cell(item, selected: i == model.selected).id(i).modifier(pick(i, item))
                                }
                            }
                        } else {
                            VStack(spacing: 2) {
                                ForEach(Array(model.results.enumerated()), id: \.offset) { i, item in
                                    row(item, selected: i == model.selected).id(i).modifier(pick(i, item))
                                }
                            }
                        }
                    }
                    .id(model.query)
                }
                .onChange(of: model.selected) { _, s in withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(s) } }
            }

            Group {
                if let t = model.toast { Text(t).foregroundStyle(Lumen.green).lineLimit(1).transition(.opacity) }
                else { Text("↑↓←→ move   ·   ↵ open   ·   ⌘C copy   ·   esc close").foregroundStyle(Lumen.textDim.opacity(0.6)) }
            }
            .font(Lumen.font(12))
            .frame(height: 14)
        }
        .padding(14)
        .frame(width: 760, height: 540)
        .background(PixelFrame(unit: 3, fillOpacity: 1))
        .scaleEffect(model.shown ? 1 : 0.97)
        .opacity(model.shown ? 1 : 0)
        .frame(width: 800, height: 580)   // room for the scale animation
        .onAppear { focused = true }
        .onChange(of: model.shown) { _, s in if s { focused = true } }
        .onKeyPress(.downArrow) { move(grid ? Self.columns : 1); return .handled }
        .onKeyPress(.upArrow) { move(grid ? -Self.columns : -1); return .handled }
        .onKeyPress(.rightArrow) { guard grid else { return .ignored }; move(1); return .handled }
        .onKeyPress(.leftArrow) { guard grid else { return .ignored }; move(-1); return .handled }
        .onKeyPress(.escape) {
            if model.query.isEmpty { model.close() } else { model.query = "" }
            return .handled
        }
        .environment(\.colorScheme, .dark)
    }

    private func move(_ d: Int) {
        let n = model.results.count
        guard n > 0 else { return }
        if abs(d) == 1 { model.selected = (model.selected + d + n) % n; return }
        // Grid rows: stay in the column, stop at the first and last row.
        let t = model.selected + d
        if t >= 0, t < n { model.selected = t } else if t >= n, model.selected / Self.columns < (n - 1) / Self.columns { model.selected = n - 1 }
    }

    /// Click to open, drag files/apps out (to the notch shelf).
    private func pick(_ i: Int, _ item: LaunchItem) -> some ViewModifier { PickModifier(model: model, index: i, item: item) }

    private struct PickModifier: ViewModifier {
        let model: LauncherModel
        let index: Int
        let item: LaunchItem
        func body(content: Content) -> some View {
            content
                .onTapGesture { model.selected = index; model.runSelected() }
                .onDrag {
                    guard let u = item.url else { return NSItemProvider() }
                    model.selected = index
                    NotificationCenter.default.post(name: .notchdockInternalDrag, object: nil)
                    return NSItemProvider(contentsOf: u) ?? NSItemProvider(object: u as NSURL)
                }
        }
    }

    @ViewBuilder private func glyph(_ item: LaunchItem, size: CGFloat, chunky: Bool) -> some View {
        if let icon = item.icon {
            if chunky { ChunkyIcon(image: icon, key: item.url.map { "app|" + $0.path } ?? item.id, size: size, px: 28) }
            else { Image(nsImage: icon).resizable().frame(width: size, height: size) }
        } else {
            Image(systemName: item.symbol).font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(item.color)
                .frame(width: size, height: size)
                .background(PixelBox(fill: Lumen.panelLight))
        }
    }

    private func cell(_ item: LaunchItem, selected: Bool) -> some View {
        VStack(spacing: 8) {
            glyph(item, size: 56, chunky: true)
            Text(item.title).font(Lumen.font(13)).foregroundStyle(Lumen.text).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity).padding(.horizontal, 8)
        }
        .frame(maxWidth: .infinity).frame(height: 112)
        .background(LumenCellBG(selected: selected))
        .contentShape(Rectangle())
    }

    private func row(_ item: LaunchItem, selected: Bool) -> some View {
        HStack(spacing: 12) {
            glyph(item, size: 32, chunky: false)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(Lumen.font(15)).foregroundStyle(Lumen.text).lineLimit(1)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle).font(Lumen.font(12)).foregroundStyle(Lumen.textDim).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            Text(item.kind.rawValue.uppercased()).font(Lumen.hud(10)).foregroundStyle(Lumen.textDim.opacity(0.8))
        }
        .padding(.leading, 12).padding(.trailing, 14).frame(height: 52)
        .background(LumenCellBG(selected: selected))
        .contentShape(Rectangle())
    }
}

// MARK: controller + global hotkey

final class LauncherPanel: NSPanel {
    var onResign: () -> Void = {}
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 580),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false   // the pixel frame needs none; a window shadow is re-traced every animation frame
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isMovableByWindowBackground = false   // rows are draggable (files to the notch)
    }
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); onResign() }
}

final class LauncherController {
    let model = LauncherModel()
    let panel = LauncherPanel()
    private var hotKeys: [EventHotKeyRef?] = []
    private(set) var shortcut = "⌥Space"

    init() {
        panel.contentView = NSHostingView(rootView: LauncherView(model: model))
        panel.onResign = { [weak self] in self?.hide() }
        model.close = { [weak self] in self?.hide() }
        registerHotKeys()
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.panel.isKeyWindow,
                  e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  e.charactersIgnoringModifiers == "c" else { return e }
            // Text selected in the search box? Let normal copy happen.
            if let tv = self.panel.firstResponder as? NSTextView, tv.selectedRange().length > 0 { return e }
            return self.model.copySelected() ? nil : e
        }
    }

    func toggle() { panel.isVisible ? hide() : show() }

    private var lastReload = Date()
    func show() {
        // Refresh the app list in the background; the cached grid shows at once.
        if Date().timeIntervalSince(lastReload) > 300 { model.reloadApps(); lastReload = Date() }
        if !model.query.isEmpty { model.query = "" } else { model.search() }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        let f = screen.frame
        panel.setFrameOrigin(NSPoint(x: f.midX - 400, y: max(f.minY, f.maxY - (f.height * 0.16).rounded() - 560)))   // 16% from the top, as in Lumen
        hideWork?.cancel()
        model.shown = false
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.12)) { self.model.shown = true }
        }
    }

    private var hideWork: DispatchWorkItem?
    func hide() {
        guard panel.isVisible, model.shown else { return }
        withAnimation(.easeOut(duration: 0.1)) { model.shown = false }
        let w = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11, execute: w)
    }

    /// ⌘Space if Spotlight has released it, and ⌥Space always as a fallback.
    private func registerHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
            guard let ctx, let event else { return noErr }
            // Other hotkeys (e.g. the window switcher) share this event target: only handle ours.
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.signature == OSType(0x4E444C43) else { return OSStatus(eventNotHandledErr) }
            let c = Unmanaged<LauncherController>.fromOpaque(ctx).takeUnretainedValue()
            DispatchQueue.main.async { c.toggle() }
            return noErr
        }, 1, &spec, me, nil)
        for (i, mods) in [cmdKey, optionKey].enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4E444C43), id: UInt32(i + 1))   // 'NDLC'
            let st = RegisterEventHotKey(UInt32(kVK_Space), UInt32(mods), id, GetApplicationEventTarget(), 0, &ref)
            if st == noErr { hotKeys.append(ref); if i == 0 { shortcut = "⌘Space" } }
        }
    }
}



/// Icon cache: NSWorkspace icons are large multi-resolution images; loading and scaling them
/// on every keystroke/open made the launcher stutter. Cached at row size.
enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func get(_ path: String) -> NSImage {
        if let i = cache[path] { return i }
        let src = NSWorkspace.shared.icon(forFile: path)
        let size = NSSize(width: 52, height: 52)
        let img = NSImage(size: size, flipped: false) { r in src.draw(in: r); return true }
        // Rasterise once so SwiftUI doesn't redraw the vector/multi-rep icon each frame.
        if let tiff = img.tiffRepresentation, let bmp = NSImage(data: tiff) { bmp.size = NSSize(width: 26, height: 26); cache[path] = bmp; return bmp }
        cache[path] = img
        return img
    }
}

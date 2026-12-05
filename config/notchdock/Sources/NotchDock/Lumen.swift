import SwiftUI

/// Lumen Pixel design tokens (ported from the Fedora shell: lumen/plasma/topbar/contents/ui/lumen.js).
/// Shared by the top bar, dock, launcher, switcher and wallpaper so macOS matches the KDE desktop.
enum Lumen {
    static let ink = Color(hex: 0x0d0821), panel = Color(hex: 0x21183f), panelLight = Color(hex: 0x2d2257)
    static let panelHover = Color(hex: 0x281d4d), meterOff = Color(hex: 0x3a2f66)
    static let lavender = Color(hex: 0xb9a6ff), shine = Color(hex: 0xe9e2ff), violet = Color(hex: 0x6b4fd8)
    static let gold = Color(hex: 0xffc857), goldShine = Color(hex: 0xfff1b8), goldShade = Color(hex: 0xc98a2b)
    static let pink = Color(hex: 0xff7ac6), cyan = Color(hex: 0x5ee6ff), green = Color(hex: 0x7cf29a), red = Color(hex: 0xff5d73)
    static let text = Color(hex: 0xf4efff), textDim = Color(hex: 0xcbbfff)
    static let hover = Color(red: 0.725, green: 0.651, blue: 1).opacity(0.12)

    /// Body font (Pixelify Sans) and HUD font (Silkscreen); both are installed in ~/Library/Fonts.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font { .custom("Pixelify Sans", fixedSize: size).weight(bold ? .bold : .regular) }
    static func hud(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "Silkscreen-Bold" : "Silkscreen", fixedSize: size) }
}

/// A crisp pixel-art box (PixelBox.qml): 1-unit outline with cut corners, a fill, a shine strip
/// along the top and a shade strip along the bottom, like a game button.
struct PixelBox: View {
    var unit: CGFloat = 2
    var outline: Color = Lumen.ink
    var fill: Color = Lumen.panel
    var shine: Color? = nil
    var shade: Color? = nil
    var bevel = true
    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            let u = unit, w = size.width, h = size.height
            func r(_ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat, _ c: Color) {
                guard rw > 0, rh > 0 else { return }
                ctx.fill(Path(CGRect(x: x, y: y, width: rw, height: rh)), with: .color(c))
            }
            r(u, 0, w - 2 * u, h, outline); r(0, u, w, h - 2 * u, outline)
            r(2 * u, u, w - 4 * u, h - 2 * u, fill); r(u, 2 * u, w - 2 * u, h - 4 * u, fill)
            if bevel {
                r(2 * u, u, w - 4 * u, u, shine ?? Lumen.shine.opacity(0.22))
                r(2 * u, h - 2 * u, w - 4 * u, u, shade ?? Color.black.opacity(0.28))
            }
        }
    }
}

/// The RPG text-box frame of the Lumen Pixel Plasma theme (theme/make-pixel-theme.py): ink outline,
/// lavender border with a shine pixel in each corner, panel fill. For dropdowns, launcher, dock, toasts.
struct PixelFrame: View {
    var unit: CGFloat = 2
    var fill: Color = Lumen.panel
    var border: Color = Lumen.lavender
    var fillOpacity: Double = 0.96
    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            let u = unit, w = size.width, h = size.height
            func r(_ x: CGFloat, _ y: CGFloat, _ rw: CGFloat, _ rh: CGFloat, _ c: Color) {
                guard rw > 0, rh > 0 else { return }
                ctx.fill(Path(CGRect(x: x, y: y, width: rw, height: rh)), with: .color(c))
            }
            // outline ring with stepped corners (CORNER rows: "..OO", ".OLL", "OLSF", "OLFF")
            r(2 * u, 0, w - 4 * u, u, Lumen.ink); r(2 * u, h - u, w - 4 * u, u, Lumen.ink)
            r(0, 2 * u, u, h - 4 * u, Lumen.ink); r(w - u, 2 * u, u, h - 4 * u, Lumen.ink)
            for (x, y) in [(u, u), (w - 2 * u, u), (u, h - 2 * u), (w - 2 * u, h - 2 * u)] { r(x, y, u, u, Lumen.ink) }
            // fill
            r(2 * u, 2 * u, w - 4 * u, h - 4 * u, fill.opacity(fillOpacity))
            // lavender border
            r(2 * u, u, w - 4 * u, u, border); r(2 * u, h - 2 * u, w - 4 * u, u, border)
            r(u, 2 * u, u, h - 4 * u, border); r(w - 2 * u, 2 * u, u, h - 4 * u, border)
            // shine pixels inside each corner
            for (x, y) in [(2 * u, 2 * u), (w - 3 * u, 2 * u), (2 * u, h - 3 * u), (w - 3 * u, h - 3 * u)] { r(x, y, u, u, Lumen.shine) }
        }
    }
}

/// Draws a pixel-art sprite from strings (PixelSprite.qml): each character is one pixel and maps
/// to a colour in `colors`; "." or unmapped characters are transparent.
struct PixelSprite: View {
    var rows: [String]
    var colors: [Character: Color]
    var pixel: CGFloat = 2
    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, _ in
            for (y, row) in rows.enumerated() {
                for (x, ch) in row.enumerated() {
                    guard let c = colors[ch] else { continue }
                    ctx.fill(Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel)), with: .color(c))
                }
            }
        }
        .frame(width: CGFloat(rows.first?.count ?? 0) * pixel, height: CGFloat(rows.count) * pixel)
    }
}

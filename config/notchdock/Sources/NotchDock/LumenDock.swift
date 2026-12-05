import AppKit
import SwiftUI

/// Chunky pixel icons, like the Lumen dock's `layer.textureSize: 24x24` with smoothing off:
/// the icon is rasterised once at a tiny size and scaled up with nearest-neighbour sampling.
enum PixelIcons {
    private static var cache: [String: NSImage] = [:]
    static func chunky(_ src: NSImage, key: String, px: Int = 24) -> NSImage {
        let k = "\(key)|\(px)"
        if let i = cache[k] { return i }
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return src }
        rep.size = NSSize(width: px, height: px)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        src.draw(in: NSRect(x: 0, y: 0, width: px, height: px), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let img = NSImage(size: NSSize(width: px, height: px))
        img.addRepresentation(rep)
        cache[k] = img
        return img
    }
}

struct ChunkyIcon: View {
    let image: NSImage
    let key: String
    var size: CGFloat = 48
    var px: Int = 24
    var body: some View {
        Image(nsImage: PixelIcons.chunky(image, key: key, px: px))
            .resizable().interpolation(.none)
            .frame(width: size, height: size)
    }
}

/// Small pixel tooltip (dock labels).
struct PixelLabel: View {
    let text: String
    var body: some View {
        Text(text).font(Lumen.font(13, bold: true)).foregroundStyle(Lumen.text)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(PixelBox(outline: Lumen.ink, fill: Lumen.panel, shine: Lumen.lavender.opacity(0.5)))
            .fixedSize()
    }
}

/// Square hover / selection background for rows and cells: violet pixel box when selected,
/// a faint lavender wash under the pointer (lumen.js `hover`).
struct LumenCellBG: View {
    var selected: Bool
    var unit: CGFloat = 3
    @ViewState private var hover = false
    var body: some View {
        ZStack {
            if selected { PixelBox(unit: unit, fill: Lumen.violet, shine: Lumen.lavender, shade: Color(hex: 0x4a36a0)) }
            else if hover { Rectangle().fill(Lumen.hover).padding(2) }
            else { Color.clear }
        }
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }
}

/// The dock's "Apps" button: a 3x3 pixel grid.
struct AppsGridSprite: View {
    var color: Color = Lumen.text
    var size: CGFloat = 48
    var body: some View {
        let rows = ["xx.xx.xx", "xx.xx.xx", "........", "xx.xx.xx", "xx.xx.xx", "........", "xx.xx.xx", "xx.xx.xx"]
        PixelSprite(rows: rows, colors: ["x": color], pixel: max(2, (size * 0.72 / 8).rounded(.down)))
            .frame(width: size, height: size)
    }
}

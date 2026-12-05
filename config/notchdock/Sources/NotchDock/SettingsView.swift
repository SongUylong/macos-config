import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    group("Dock") {
                        toggleRow("Show the dock", $settings.showDock)
                        toggleRow("Auto-hide (reveal at bottom edge)", $settings.autoHideDock)
                        sliderRow("Icon size", value: $settings.iconSize, range: 32...80, label: "\(Int(settings.iconSize)) pt")
                        sliderRow("Magnification", value: $settings.magnification, range: 1...2.2,
                                  label: String(format: "%.1f×", settings.magnification))
                    }
                    group("Top bar") { toggleRow("Show top bar", $settings.showTopBar) }
                    group("Notch shelf") {
                        toggleRow("Show file shelf in the notch", $settings.showNotchShelf)
                        note("Drag files onto the notch to park them. Hover to open the shelf, drag a file back out to use it, double-click to open.")
                    }
                    group("Keyboard") {
                        toggleRow("Turn off the built-in keyboard while an external one is connected", $settings.disableBuiltInKeyboard)
                        note("The trackpad keeps working. The media keys on the top row still work.")
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 520, height: 500)
        .background(Lumen.panel)
        .tint(Lumen.gold)
        .preferredColorScheme(.dark)
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(Lumen.hud(12)).foregroundStyle(Lumen.gold)
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(PixelBox(fill: Lumen.panelLight))
        }
    }

    private func toggleRow(_ title: String, _ value: Binding<Bool>) -> some View {
        HStack {
            Text(title).font(Lumen.font(14)).foregroundStyle(Mocha.text)
            Spacer(minLength: 12)
            ToggleSwitch(on: value.wrappedValue) { value.wrappedValue.toggle() }
        }
    }

    /// BarSlider works in 0...100; this maps it onto the setting's own range.
    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, label: String) -> some View {
        let pct = Binding(get: { (value.wrappedValue - range.lowerBound) / (range.upperBound - range.lowerBound) * 100 },
                          set: { value.wrappedValue = range.lowerBound + $0 / 100 * (range.upperBound - range.lowerBound) })
        return HStack(spacing: 10) {
            Text(title).font(Lumen.font(14)).foregroundStyle(Mocha.text).frame(width: 110, alignment: .leading)
            BarSlider(value: pct, color: Lumen.gold) { _ in }
            Text(label).font(Lumen.hud(11)).foregroundStyle(Mocha.subtext).frame(width: 44, alignment: .trailing)
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(Lumen.font(12)).foregroundStyle(Mocha.subtext).fixedSize(horizontal: false, vertical: true)
    }

    /// Same material and stroke as the dock bar, so the window header and the dock match.
    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "dock.rectangle")
                .font(Lumen.font(21, bold: true))
                .frame(width: 36, height: 36)
                .background(PixelBox(fill: Lumen.panelLight))
                .foregroundStyle(Lumen.gold)
            VStack(alignment: .leading, spacing: 1) {
                Text("NOTCHDOCK").font(Lumen.hud(15)).foregroundStyle(Lumen.text)
                Text("Top bar, dock and notch shelf").font(Lumen.font(12)).foregroundStyle(Mocha.subtext)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(PixelFrame())
        .padding(.horizontal, 12)
        .padding(.top, 34)   // clears the traffic lights in the transparent title bar
        .padding(.bottom, 4)
    }
}

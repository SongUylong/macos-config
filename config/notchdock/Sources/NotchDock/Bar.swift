import SwiftUI

/// SwiftUI's `State` property wrapper under another name. From the macOS 27 SDK `@ViewState` is a
/// macro whose plugin ships only with Xcode, so a Command Line Tools build fails with
/// "SwiftUIMacros.StateMacro could not be found". The alias names the wrapper type directly.
typealias ViewState<Value> = SwiftUI.State<Value>

/// The shared panel look: the Lumen Pixel RPG frame (ink outline, lavender border, panel fill).
/// `radius` is kept for older call sites; pixel frames have stepped corners instead.
struct BarBackground: View {
    var radius: CGFloat = 18
    var body: some View { PixelFrame() }
}

/// The glass look shared by every NotchDock surface: macOS Liquid Glass with a dark Mocha tint,
/// or a thin material on older macOS. Glass re-blurs what is behind it, so it is only used on
/// small pieces (top bar pills) and on surfaces that are on screen briefly (dock, launcher, shelf).
extension View {
    /// clear: Apple's see-through glass (strong edge refraction, little frosting) for small pieces;
    /// otherwise the regular glass, which frosts more so text on big panels stays readable.
    /// interactive: the glass flexes and glows under the pointer.
    /// dim: a dark layer inside the glass (Liquid Glass's own tint is too faint to darken it);
    /// 0.7+ for panels with text, lower for small pills.
    @ViewBuilder func glass<S: Shape>(_ shape: S, tint: Color = Mocha.crust.opacity(0.4), dim: Double = 0.45,
                                      clear: Bool = false, interactive: Bool = false) -> some View {
        if #available(macOS 26.0, *) {
            self.background(shape.fill(Mocha.crust.opacity(dim)))
                .glassEffect((clear ? Glass.clear : Glass.regular).tint(tint).interactive(interactive), in: shape)
        } else {
            self.background(shape.fill(.ultraThinMaterial).overlay(shape.fill(Mocha.crust.opacity(max(dim, 0.5)))))
                .overlay(shape.stroke(Color.white.opacity(0.12), lineWidth: 1))
        }
    }
}

/// Lets neighbouring glass pieces share one blur pass (cheaper than blurring each separately).
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: Content
    var body: some View {
        if #available(macOS 26.0, *) { GlassEffectContainer(spacing: spacing) { content } } else { content }
    }
}

/// A transparent, non-activating floating panel that hosts SwiftUI content.
final class FloatingPanel: NSPanel {
    /// inFullScreen: false keeps the panel off full-screen desktops (the top bar and dock get out
    /// of the way of a full-screen app); the launcher and shelf still appear there.
    init(rect: NSRect, level: NSWindow.Level, inFullScreen: Bool = true) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if inFullScreen { collectionBehavior.insert(.fullScreenAuxiliary) }
        isMovable = false
        hidesOnDeactivate = false
    }
    override var canBecomeKey: Bool { true }
    // Keep panels exactly where we put them (no pushing below the menu bar / notch).
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosting view that reacts to the first click even when its window isn't key
/// (otherwise the first click on a bar pill is swallowed).
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// Set by the top bar: scrolling over the bar steps workspaces (+1 = next, -1 = previous),
    /// like Lumen's WheelHandler. Only runs while the pointer scrolls over the bar, so it costs nothing at rest.
    var onScroll: ((Int) -> Void)?
    private var scrollAcc: CGFloat = 0
    private var scrollFired = false
    private var lastStep = Date.distantPast
    override func scrollWheel(with e: NSEvent) {
        guard let onScroll else { super.scrollWheel(with: e); return }
        if e.phase == [] && e.momentumPhase == [] {            // mouse wheel: one step per notch, rate-limited
            guard e.scrollingDeltaY != 0, Date().timeIntervalSince(lastStep) > 0.12 else { return }
            lastStep = Date(); onScroll(e.scrollingDeltaY > 0 ? -1 : 1); return
        }
        if e.momentumPhase != [] { return }                    // trackpad: one step per gesture
        if e.phase.contains(.began) { scrollAcc = 0; scrollFired = false }
        scrollAcc += e.scrollingDeltaY
        if !scrollFired, abs(scrollAcc) > 24 { scrollFired = true; onScroll(scrollAcc > 0 ? -1 : 1) }
    }
    required init(rootView: Content) {
        super.init(rootView: rootView)
        sizingOptions = []   // we size the panel ourselves; don't let SwiftUI clamp it
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }
}

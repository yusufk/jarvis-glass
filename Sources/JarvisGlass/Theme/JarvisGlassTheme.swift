import SwiftUI

/// Live optical translucency modes for the J.A.R.V.I.S. glass surface.
enum GlassAppearance: String, Codable, Sendable, CaseIterable {
    case pane     // Ultra-translucent etched glass pane over live desktop
    case frosted  // Balanced translucent Liquid Glass / HUD frost
    case tinted   // Deeper dark-cyan glass for bright wallpapers

    var label: String {
        switch self {
        case .pane: return "Optical Pane"
        case .frosted: return "Frosted Glass"
        case .tinted: return "Deep Tinted"
        }
    }

    var backdropAlpha: CGFloat {
        switch self {
        case .pane: return 0.34
        case .frosted: return 0.72
        case .tinted: return 0.90
        }
    }
}

private struct JarvisGlassAppearanceKey: EnvironmentKey {
    static let defaultValue: GlassAppearance = .pane
}

extension EnvironmentValues {
    var jarvisGlassAppearance: GlassAppearance {
        get { self[JarvisGlassAppearanceKey.self] }
        set { self[JarvisGlassAppearanceKey.self] = newValue }
    }
}

/// Centralized J.A.R.V.I.S. visual tokens, chamfered avionics geometry,
/// Liquid Glass modifiers, and accessibility fallbacks.
///
/// Design discipline:
/// - Single signal hue (cool cyan) carries the light.
/// - Amber and red are reserved strictly for warning/attention states.
/// - Hairline 45° chamfered frames + hover-snapping corner brackets provide structure.
/// - Calm motion (no glitches or scanlines), respecting Reduce Motion & Reduce Transparency.
enum JarvisTheme {
    // Signal hue
    static let cyanAccent = Color(red: 0.22, green: 0.88, blue: 0.98)
    static let cyanTint = Color.cyan.opacity(0.15)
    static let cyanSubtle = Color.cyan.opacity(0.08)

    // Strict status-only colors (never decorative)
    static let amberWarning = Color(red: 1.0, green: 0.72, blue: 0.20)
    static let redAlert = Color(red: 1.0, green: 0.34, blue: 0.34)

    // Near-black glass & Reduce Transparency fallbacks
    static let deepSlateFallback = Color(red: 0.04, green: 0.06, blue: 0.09)
    static let elevatedSlateFallback = Color(red: 0.08, green: 0.11, blue: 0.16)

    // Specular 1px hairline gradient
    static let specularTop = Color.white.opacity(0.30)
    static let specularMid = Color.cyan.opacity(0.28)
    static let specularBottom = Color.white.opacity(0.06)

    static let hudCornerRadius: CGFloat = 18
    static let hudChamfer: CGFloat = 16
    static let cardChamfer: CGFloat = 12
    static let controlChamfer: CGFloat = 7
}

/// 45-degree chamfered avionics panel shape conforming to `InsettableShape`
/// so it works directly with `.glassEffect(_:in:)` and `.strokeBorder(_:lineWidth:)`.
struct ChamferedRect: InsettableShape {
    var cut: CGFloat
    var insetAmount: CGFloat = 0

    func inset(by amount: CGFloat) -> ChamferedRect {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let c = min(cut, min(r.width, r.height) / 3)

        var path = Path()
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        path.closeSubpath()
        return path
    }
}

/// Crisp 1px L-shaped avionics corner brackets that subtly snap inward and brighten on hover.
struct CornerBracketsOverlay: View {
    var length: CGFloat = 10
    var color: Color = JarvisTheme.cyanAccent
    var isHovered: Bool = false

    var body: some View {
        let inset: CGFloat = isHovered ? 2 : 5
        let opacity: Double = isHovered ? 0.92 : 0.38

        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height

            Path { p in
                // Top-left
                p.move(to: CGPoint(x: inset, y: inset + length))
                p.addLine(to: CGPoint(x: inset, y: inset))
                p.addLine(to: CGPoint(x: inset + length, y: inset))

                // Top-right
                p.move(to: CGPoint(x: w - inset - length, y: inset))
                p.addLine(to: CGPoint(x: w - inset, y: inset))
                p.addLine(to: CGPoint(x: w - inset, y: inset + length))

                // Bottom-right
                p.move(to: CGPoint(x: w - inset, y: h - inset - length))
                p.addLine(to: CGPoint(x: w - inset, y: h - inset))
                p.addLine(to: CGPoint(x: w - inset - length, y: h - inset))

                // Bottom-left
                p.move(to: CGPoint(x: inset + length, y: h - inset))
                p.addLine(to: CGPoint(x: inset, y: h - inset))
                p.addLine(to: CGPoint(x: inset, y: h - inset - length))
            }
            .stroke(color.opacity(opacity), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

/// Calm, slowly rotating segmented radial ring instrument — the central J.A.R.V.I.S. anchor.
struct JarvisRadialCoreView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var size: CGFloat = 36
    var isActive: Bool = false
    var accent: Color = JarvisTheme.cyanAccent

    @State private var outerAngle: Double = 0
    @State private var innerAngle: Double = 0

    var body: some View {
        ZStack {
            // Outer segmented ring (3 arcs)
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .trim(from: 0.04, to: 0.26)
                    .stroke(
                        accent.opacity(isActive ? 0.95 : 0.65),
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .butt)
                    )
                    .rotationEffect(.degrees(Double(index) * 120 + outerAngle))
            }

            // Inner counter-rotating dashed arc
            Circle()
                .inset(by: size * 0.16)
                .stroke(
                    accent.opacity(isActive ? 0.8 : 0.35),
                    style: StrokeStyle(lineWidth: 1, dash: [3, 4])
                )
                .rotationEffect(.degrees(innerAngle))

            // Subtle core focal glow
            Circle()
                .fill(accent.opacity(isActive ? 0.28 : 0.12))
                .frame(width: size * 0.48, height: size * 0.48)

            Image(systemName: isActive ? "waveform" : "aqi.medium")
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) {
                outerAngle = 360
            }
            withAnimation(.linear(duration: 28).repeatForever(autoreverses: false)) {
                innerAngle = -360
            }
        }
    }
}

/// Discrete segmented meter inspired by avionics readouts.
/// Single cyan hue during nominal load; shifts to amber/red strictly on high thresholds.
struct SegmentedMeterView: View {
    var fraction: Double
    var segments: Int = 20
    var warningThreshold: Double = 0.78
    var criticalThreshold: Double = 0.92

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        let activeCount = Int((clamped * Double(segments)).rounded(.up))
        let fillColor: Color = {
            if clamped >= criticalThreshold { return JarvisTheme.redAlert }
            if clamped >= warningThreshold { return JarvisTheme.amberWarning }
            return JarvisTheme.cyanAccent
        }()

        HStack(spacing: 2.5) {
            ForEach(0..<segments, id: \.self) { index in
                Rectangle()
                    .fill(index < activeCount ? fillColor.opacity(0.9) : Color.white.opacity(0.09))
                    .frame(maxWidth: .infinity)
                    .frame(height: 8)
            }
        }
    }
}

/// Fine horizontal tick ruler for cockpit-grade telemetry alignment.
struct TickRulerView: View {
    var tickCount: Int = 25

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(0..<tickCount, id: \.self) { index in
                let isMajor = index % 6 == 0
                Rectangle()
                    .fill(JarvisTheme.cyanAccent.opacity(isMajor ? 0.5 : 0.2))
                    .frame(width: 1, height: isMajor ? 5 : 2.5)
                if index < tickCount - 1 {
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(height: 5)
    }
}

/// Applies macOS 26 Liquid Glass (`Glass.clear` in `.pane` mode, `Glass.regular` in
/// `.frosted`/`.tinted`), crisp 1px specular hairline border + subtle diagonal optical sheen,
/// non-double-stacked translucency on macOS 15, and a high-contrast dark slate fallback
/// when `accessibilityReduceTransparency` is enabled.
struct JarvisGlassSurface<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.jarvisGlassAppearance) private var appearance

    let shape: S
    let interactive: Bool
    let tint: Color

    init(shape: S, interactive: Bool = false, tint: Color = JarvisTheme.cyanTint) {
        self.shape = shape
        self.interactive = interactive
        self.tint = tint
    }

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(JarvisTheme.deepSlateFallback, in: shape)
                .overlay(
                    shape.strokeBorder(
                        JarvisTheme.cyanAccent.opacity(0.55),
                        lineWidth: 1
                    )
                )
        } else if #available(macOS 26, *) {
            content
                .glassEffect(configuredGlass, in: shape)
                .overlay(opticalSheen)
                .overlay(specularHairline)
        } else {
            content
                .background(fallbackFill, in: shape)
                .overlay(opticalSheen)
                .overlay(specularHairline)
        }
    }

    @available(macOS 26, *)
    private var configuredGlass: Glass {
        let base: Glass = switch appearance {
        case .pane:
            Glass.clear.tint(Color.cyan.opacity(0.06))
        case .frosted:
            Glass.regular.tint(tint)
        case .tinted:
            Glass.regular.tint(Color.cyan.opacity(0.22))
        }
        return interactive ? base.interactive() : base
    }

    private var fallbackFill: AnyShapeStyle {
        switch appearance {
        case .pane:
            // Pure optical glass pane: relies on the window's light backdrop blur
            // without double-stacking `.ultraThinMaterial` on every card.
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color.cyan.opacity(0.06),
                        Color.black.opacity(0.14),
                        Color.black.opacity(0.20)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        case .frosted:
            return AnyShapeStyle(.ultraThinMaterial)
        case .tinted:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.09, blue: 0.14).opacity(0.76),
                        Color(red: 0.03, green: 0.06, blue: 0.10).opacity(0.84)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
        }
    }

    /// Subtle top-left diagonal glass reflection so even ultra-clear panes read as physical glass.
    private var opticalSheen: some View {
        shape
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(appearance == .pane ? 0.11 : 0.06),
                        Color.cyan.opacity(appearance == .pane ? 0.04 : 0.02),
                        Color.clear,
                        Color.white.opacity(appearance == .pane ? 0.03 : 0.01)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .allowsHitTesting(false)
    }

    private var specularHairline: some View {
        shape.strokeBorder(
            LinearGradient(
                colors: [
                    Color.white.opacity(appearance == .pane ? 0.46 : 0.30),
                    JarvisTheme.cyanAccent.opacity(appearance == .pane ? 0.34 : 0.28),
                    Color.white.opacity(appearance == .pane ? 0.10 : 0.06)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            lineWidth: 1
        )
        .allowsHitTesting(false)
    }
}

/// Conditional wrapper that applies `.glassEffectID(_:in:)` on macOS 26+.
/// On macOS 15, intentionally returns `content` unchanged rather than using
/// `.matchedGeometryEffect`, which overrides layout frames and clips resized NSPanels.
struct JarvisGlassMorphID<ID: Hashable & Sendable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffectID(id, in: namespace)
        } else {
            content
        }
    }
}

/// Single-container wrapper for `GlassEffectContainer` (macOS 26+) to preserve
/// 120Hz ProMotion performance by keeping simultaneous live glass containers minimal.
struct JarvisGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    func jarvisGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        tint: Color = JarvisTheme.cyanTint
    ) -> some View {
        modifier(JarvisGlassSurface(shape: shape, interactive: interactive, tint: tint))
    }

    func jarvisGlassID<ID: Hashable & Sendable>(
        _ id: ID,
        in namespace: Namespace.ID
    ) -> some View {
        modifier(JarvisGlassMorphID(id: id, namespace: namespace))
    }
}

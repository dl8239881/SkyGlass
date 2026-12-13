import SwiftUI

// Liquid Glass helpers.
// iOS 26 SDK (Xcode 26 / Swift 6.2): uses glassEffect(_:in:), Glass.regular.tint(_:).interactive(),
// GlassEffectContainer and the .glass / .glassProminent button styles.
// Older SDKs or iOS 17–25 at runtime fall back to .ultraThinMaterial.
// The compiler(>=6.2) guard keeps the project building with Xcode 16 too.

extension View {
    /// Rounded-rect glass card.
    @ViewBuilder
    func glassCard(cornerRadius: CGFloat = 24, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive),
                             in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            self.materialFallback(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint)
        }
        #else
        self.materialFallback(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous), tint: tint)
        #endif
    }

    /// Capsule glass (chips, banners, pills).
    @ViewBuilder
    func glassCapsule(tint: Color? = nil, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: interactive), in: Capsule())
        } else {
            self.materialFallback(Capsule(), tint: tint)
        }
        #else
        self.materialFallback(Capsule(), tint: tint)
        #endif
    }

    /// Circular glass (map buttons).
    @ViewBuilder
    func glassCircle(tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(Self.makeGlass(tint: tint, interactive: true), in: Circle())
        } else {
            self.materialFallback(Circle(), tint: tint)
        }
        #else
        self.materialFallback(Circle(), tint: tint)
        #endif
    }

    func materialFallback<S: InsettableShape>(_ shape: S, tint: Color?) -> some View {
        self
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.18)) }
                    shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                }
            }
            .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }

    /// Glass button style with fallback.
    @ViewBuilder
    func glassButton(prominent: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
        #else
        if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static func makeGlass(tint: Color?, interactive: Bool) -> Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint.opacity(0.35)) }
        if interactive { g = g.interactive() }
        return g
    }
    #endif
}

/// Groups glass shapes so they blend/morph together on iOS 26; plain stack before.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// Round glass icon button used over the map.
struct GlassIconButton: View {
    let systemName: String
    var tint: Color? = nil
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isOn ? Color.cyan : Color.primary)
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassCircle(tint: isOn ? .cyan : tint)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

import SwiftUI

/// Superficie de cristal "Llego": base nativa (`glassEffect` en iOS 26, material antes) más un borde
/// especular, un brillo superior que reacciona al toque y una sombra. No sustituye al cristal del sistema.
/// shortcut: solo cápsula (un círculo es una cápsula cuadrada), amplía a otras formas si hace falta.
struct LlegoGlassSurface: ViewModifier {
    var tint: Color?
    var pressed = false
    var interactive = true

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        content
            .modifier(GlassBase(tint: tint, reduceTransparency: reduceTransparency, pressed: pressed, interactive: interactive))
            .modifier(LlegoGlassHighlights(pressed: pressed))
            .shadow(color: (tint ?? .black).opacity(pressed ? 0.28 : 0.14), radius: pressed ? 14 : 8, y: pressed ? 3 : 5)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: pressed)
    }
}

/// Solo el brillo y el borde especular (sin cristal propio): para ponerlos sobre una superficie que ya
/// dibuja el sistema, como el acessory de la barra de pestañas.
struct LlegoGlassHighlights: ViewModifier {
    var pressed = false

    func body(content: Content) -> some View {
        content
            .overlay { sheen }
            .overlay { rim }
    }

    // Brillo de arriba hacia abajo: el "reflejo" del cristal curvo. Se enciende al tocar.
    private var sheen: some View {
        Capsule()
            .fill(LinearGradient(
                colors: [.white.opacity(pressed ? 0.42 : 0.24), .white.opacity(0)],
                startPoint: .top, endPoint: .center))
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }

    // Borde especular: luz fuerte en las esquinas opuestas (arriba-izquierda y abajo-derecha), casi nada en los lados.
    private var rim: some View {
        Capsule()
            .strokeBorder(
                AngularGradient(
                    stops: [
                        .init(color: .white.opacity(0.95), location: 0.0),
                        .init(color: .white.opacity(0.08), location: 0.18),
                        .init(color: .white.opacity(0.08), location: 0.32),
                        .init(color: .white.opacity(0.7), location: 0.5),
                        .init(color: .white.opacity(0.08), location: 0.68),
                        .init(color: .white.opacity(0.08), location: 0.82),
                        .init(color: .white.opacity(0.95), location: 1.0),
                    ],
                    center: .center, angle: .degrees(-45)),
                lineWidth: pressed ? 1.5 : 1)
            .blendMode(.plusLighter)
            .allowsHitTesting(false)
    }
}

private struct GlassBase: ViewModifier {
    let tint: Color?
    let reduceTransparency: Bool
    let pressed: Bool
    let interactive: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            // `.interactive()` ya da el rebote nativo al tocar: no se añade otro scaleEffect.
            content.glassEffect(
                interactive
                    ? .regular.tint(tint?.opacity(0.55)).interactive()
                    : .regular.tint(tint?.opacity(0.55)),
                in: Capsule())
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .background(Capsule().fill(tint?.opacity(0.35) ?? .clear))
                .scaleEffect(interactive && pressed ? 0.95 : 1)
        }
    }
}

extension View {
    func llegoGlassHighlights() -> some View { modifier(LlegoGlassHighlights()) }

    func llegoGlassSurface(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(LlegoGlassSurface(tint: tint, interactive: interactive))
    }
}

/// Botón de cristal Llego: `LlegoGlassSurface` + háptico suave al tocar.
struct LlegoGlassButtonStyle: ButtonStyle {
    var tint: Color?
    var padded = true

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .padding(.horizontal, padded ? 20 : 0)
            .padding(.vertical, padded ? 12 : 0)
            .modifier(LlegoGlassSurface(tint: tint, pressed: pressed))
            .sensoryFeedback(.impact(flexibility: .soft), trigger: pressed) { _, new in new }
    }
}

extension ButtonStyle where Self == LlegoGlassButtonStyle {
    static var llegoGlass: LlegoGlassButtonStyle { .init() }
    /// `padded: false` para botones de icono que ya fijan su propio `frame`.
    static func llegoGlass(tint: Color? = nil, padded: Bool = true) -> LlegoGlassButtonStyle {
        .init(tint: tint, padded: padded)
    }
}

#Preview("Botones de cristal") {
    ZStack {
        LinearGradient(colors: [.llegoPrimary, .llegoAccent, .llegoSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()
        VStack(spacing: 24) {
            Button("Añadir al carrito") {}
                .buttonStyle(.llegoGlass)
            Button { } label: { Label("Pagar", systemImage: "creditcard") }
                .buttonStyle(.llegoGlass(tint: .llegoPrimary))
            Button { } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .buttonStyle(.llegoGlass(padded: false))
        }
        .foregroundStyle(.white)
        .fontWeight(.semibold)
    }
}

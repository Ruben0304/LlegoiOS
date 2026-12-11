import SwiftUI

/// Colores del brillo estilo Apple Intelligence: violeta, rosa, azul, rojo y naranja en un ciclo continuo.
enum IntelligencePalette {
    static let colors: [Color] = [
        Color(red: 0.74, green: 0.51, blue: 0.95),  // violeta
        Color(red: 0.96, green: 0.73, blue: 0.92),  // rosa
        Color(red: 0.55, green: 0.60, blue: 1.00),  // azul
        Color(red: 0.67, green: 0.43, blue: 0.93),  // lila
        Color(red: 1.00, green: 0.40, blue: 0.47),  // rojo
        Color(red: 1.00, green: 0.73, blue: 0.44),  // naranja
        Color(red: 0.78, green: 0.53, blue: 1.00),  // violeta claro
    ]

    /// Cierra el ciclo para que el degradado angular no tenga costura.
    static var loop: [Color] { colors + [colors[0]] }
}

/// Halo luminoso en el contorno de la pantalla. Son dos texturas con los colores desplazados que se alternan:
/// el color "fluye" animando solo opacidades. Cada textura se rasteriza una vez con `drawingGroup`
/// (girar el degradado o animar desenfoques obligaría a redibujar la pantalla entera en cada fotograma).
struct IntelligenceEdgeGlow: View {
    /// 0 apagado, 1 a plena intensidad.
    var intensity: CGFloat
    var cornerRadius: CGFloat = 54
    @State private var shifted = false

    var body: some View {
        ZStack {
            glow(angle: 0).opacity(shifted ? 0 : 1)
            glow(angle: 150).opacity(shifted ? 1 : 0)
        }
        .opacity(Double(min(1, max(0, intensity))))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) { shifted = true }
        }
    }

    private func glow(angle: Double) -> some View {
        let gradient = AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: .degrees(angle))
        return ZStack {
            layer(gradient, width: 3, blur: 0, opacity: 1)
            layer(gradient, width: 10, blur: 8, opacity: 0.85)
            layer(gradient, width: 24, blur: 20, opacity: 0.6)
            layer(gradient, width: 46, blur: 40, opacity: 0.35)
        }
        .drawingGroup()
    }

    private func layer(_ gradient: AngularGradient, width: CGFloat, blur: CGFloat, opacity: Double) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(gradient, lineWidth: width)
            .blur(radius: blur)
            .opacity(opacity)
    }
}

/// Lo que se ve mientras se mantiene pulsado: un halo arcoíris que crece bajo el dedo y el borde que se enciende.
struct IntelligencePressEffect: View {
    /// 0...1, avance del mantenido.
    var progress: CGFloat
    var origin: CGPoint

    var body: some View {
        ZStack {
            IntelligenceEdgeGlow(intensity: progress)

            // Un degradado radial ya difuminado: crecer y aparecer son solo transformaciones.
            Circle()
                .fill(RadialGradient(
                    colors: [
                        IntelligencePalette.colors[1].opacity(0.9),
                        IntelligencePalette.colors[0].opacity(0.6),
                        IntelligencePalette.colors[2].opacity(0.3),
                        .clear,
                    ],
                    center: .center, startRadius: 0, endRadius: 150))
                .frame(width: 300, height: 300)
                .scaleEffect(0.2 + 0.8 * progress)
                .opacity(Double(progress))
                .position(origin)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Apertura de la IA: el contenido se funde y el halo de Apple Intelligence se enciende en el contorno de la
/// pantalla, fluye unos instantes y se apaga. Pensado para un `fullScreenCover` sin transición.
struct IntelligenceReveal<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var contentOpacity: Double = 0
    @State private var glow: CGFloat = 0
    @State private var showGlow = true

    var body: some View {
        ZStack {
            content.opacity(contentOpacity)
            if showGlow {
                IntelligenceEdgeGlow(intensity: glow)
            }
        }
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            contentOpacity = 1
            showGlow = false
            return
        }
        withAnimation(.easeOut(duration: 0.4)) { contentOpacity = 1 }
        // Encender y apagar son dos animaciones seguidas sobre el mismo valor: no pueden ir a la vez.
        Task {
            withAnimation(.easeOut(duration: 0.35)) { glow = 1 }
            try? await Task.sleep(for: .milliseconds(1100))
            withAnimation(.easeInOut(duration: 1.4)) { glow = 0 }
            try? await Task.sleep(for: .milliseconds(1500))
            showGlow = false
        }
    }
}

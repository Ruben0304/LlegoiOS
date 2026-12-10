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

/// Borde luminoso en el contorno de la pantalla. Es estático y se rasteriza una sola vez con
/// `drawingGroup`: animar `intensity` solo cambia la opacidad de una textura, que es barato.
/// (Girar el degradado o animar los desenfoques obliga a redibujar la pantalla entera en cada fotograma.)
struct IntelligenceEdgeGlow: View {
    /// 0 apagado, 1 a plena intensidad.
    var intensity: CGFloat
    var cornerRadius: CGFloat = 54

    var body: some View {
        let gradient = AngularGradient(colors: IntelligencePalette.loop, center: .center)
        ZStack {
            layer(gradient, width: 3, blur: 0, opacity: 1)
            layer(gradient, width: 10, blur: 8, opacity: 0.8)
            layer(gradient, width: 22, blur: 20, opacity: 0.5)
        }
        .drawingGroup()
        .opacity(Double(min(1, max(0, intensity))))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

/// Apertura de la IA: una onda arcoíris sale desde `origin` (coordenadas de pantalla) hasta cubrirla, mientras
/// el contenido se funde por debajo y el borde luminoso se apaga. Pensado para un `fullScreenCover` sin transición.
struct IntelligenceReveal<Content: View>: View {
    let origin: CGPoint
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var wave: CGFloat = 0
    @State private var contentOpacity: Double = 0
    @State private var edge: CGFloat = 0

    var body: some View {
        ZStack {
            content.opacity(contentOpacity)
            GeometryReader { proxy in
                RainbowWave(progress: wave, origin: origin, screen: proxy.size)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            IntelligenceEdgeGlow(intensity: edge)
        }
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            contentOpacity = 1
            return
        }
        withAnimation(.easeOut(duration: 0.95)) { wave = 1 }
        withAnimation(.easeIn(duration: 0.4).delay(0.12)) { contentOpacity = 1 }
        // Dos animaciones seguidas sobre el mismo valor: la segunda pisaría a la primera si fueran a la vez.
        Task {
            withAnimation(.easeOut(duration: 0.3)) { edge = 1 }
            try? await Task.sleep(for: .milliseconds(650))
            withAnimation(.easeInOut(duration: 1.2)) { edge = 0 }
        }
    }
}

/// Anillo arcoíris que se expande. Es un único degradado radial (sin desenfoques ni máscaras); `Animatable`
/// hace que SwiftUI recalcule los radios en cada fotograma de la animación.
private struct RainbowWave: View, Animatable {
    var progress: CGFloat
    let origin: CGPoint
    let screen: CGSize

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let farthest = hypot(max(origin.x, screen.width - origin.x), max(origin.y, screen.height - origin.y))
        let band: CGFloat = 220
        let outer = (farthest + band) * progress
        let center = UnitPoint(x: origin.x / max(1, screen.width), y: origin.y / max(1, screen.height))
        let wave = IntelligencePalette.colors.map { $0.opacity(0.85) }
        Rectangle()
            .fill(RadialGradient(
                colors: [.clear] + wave + [.clear],
                center: center, startRadius: max(0, outer - band), endRadius: max(1, outer)))
            // Al llegar a los bordes la onda se desvanece.
            .opacity(Double(max(0, 1 - pow(progress, 4))))
    }
}

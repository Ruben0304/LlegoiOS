import SwiftUI

/// Colores del brillo estilo Apple Intelligence: violeta, rosa, azul, rojo y naranja en un ciclo continuo.
enum IntelligencePalette {
    // Más saturados que los pasteles de Apple: sobre un fondo claro, los pasteles casi no se ven.
    static let colors: [Color] = [
        Color(red: 0.62, green: 0.35, blue: 1.00),  // violeta
        Color(red: 1.00, green: 0.45, blue: 0.80),  // rosa
        Color(red: 0.30, green: 0.50, blue: 1.00),  // azul
        Color(red: 0.55, green: 0.30, blue: 0.95),  // lila
        Color(red: 1.00, green: 0.30, blue: 0.40),  // rojo
        Color(red: 1.00, green: 0.62, blue: 0.25),  // naranja
        Color(red: 0.70, green: 0.40, blue: 1.00),  // violeta claro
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
    /// Cuánto del contorno se ha dibujado: 0 nada, 1 todo. Empieza en el centro del borde inferior y sube por los dos lados.
    var trim: CGFloat = 1
    var cornerRadius: CGFloat = 54
    @State private var shifted = false

    var body: some View {
        ZStack {
            glow(angle: 0).opacity(shifted ? 0 : 1)
            glow(angle: 150).opacity(shifted ? 1 : 0)
        }
        .opacity(Double(min(1, max(0, intensity))))
        .ignoresSafeArea()
        // La textura se rasteriza entera una vez; esta máscara (un trazo sin desenfoque) solo descubre la parte ya "dibujada".
        .mask {
            BorderTrace(progress: trim, cornerRadius: cornerRadius)
                .stroke(style: StrokeStyle(lineWidth: 170, lineCap: .round))
                .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) { shifted = true }
        }
    }

    private func glow(angle: Double) -> some View {
        let gradient = AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: .degrees(angle))
        return ZStack {
            layer(gradient, width: 4, blur: 0, opacity: 1)
            layer(gradient, width: 9, blur: 6, opacity: 0.95)
            layer(gradient, width: 16, blur: 14, opacity: 0.65)
            layer(gradient, width: 26, blur: 22, opacity: 0.35)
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

/// Recorrido del contorno desde el centro del borde inferior hacia arriba por ambos lados; con `progress` 1
/// las dos mitades se encuentran en el centro del borde superior.
private struct BorderTrace: Shape {
    var progress: CGFloat
    var cornerRadius: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var right = Path()
        right.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        right.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                     tangent2End: CGPoint(x: rect.maxX, y: rect.minY), radius: cornerRadius)
        right.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                     tangent2End: CGPoint(x: rect.midX, y: rect.minY), radius: cornerRadius)
        right.addLine(to: CGPoint(x: rect.midX, y: rect.minY))

        let mirror = CGAffineTransform(translationX: rect.width, y: 0).scaledBy(x: -1, y: 1)
        let t = min(1, max(0, progress))
        var result = right.trimmedPath(from: 0, to: t)
        result.addPath(right.applying(mirror).trimmedPath(from: 0, to: t))
        return result
    }
}

/// Lo que se ve mientras se mantiene pulsado: un halo arcoíris que crece bajo el dedo y el borde que se enciende.
struct IntelligencePressEffect: View {
    /// 0...1, avance del mantenido.
    var progress: CGFloat
    var origin: CGPoint

    var body: some View {
        ZStack {
            // Inicio se lava hacia el color de fondo al final del mantenido: el cover opaco de la IA llega sin corte.
            Color(.systemBackground)
                .ignoresSafeArea()
                .opacity(Double(max(0, (progress - 0.7) / 0.3)))

            // El halo nace en el borde inferior y rodea la pantalla a medida que avanza el mantenido.
            IntelligenceEdgeGlow(intensity: min(1, progress * 5), trim: progress)
                // El mantenido avanza a saltos de 50 ms: interpolarlos hace el recorrido continuo.
                .animation(.linear(duration: 0.06), value: progress)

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

/// Apertura de la IA: la pantalla surge desde abajo (fundido y un ligero crecimiento) con el halo ya completo
/// alrededor, que fluye unos instantes y se apaga. Pensado para un `fullScreenCover` sin transición.
struct IntelligenceReveal<Content: View>: View {
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var emerge: CGFloat = 0
    /// Arranca encendido: el mantenido ya dejó el contorno completo y no debe haber un corte.
    @State private var glow: CGFloat = 1
    @State private var showGlow = true

    var body: some View {
        ZStack {
            content
                .opacity(Double(emerge))
                .scaleEffect(0.93 + 0.07 * emerge, anchor: .bottom)
                .offset(y: (1 - emerge) * 50)
            if showGlow {
                IntelligenceEdgeGlow(intensity: glow)
            }
        }
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            emerge = 1
            showGlow = false
            return
        }
        withAnimation(.easeOut(duration: 0.7)) { emerge = 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            withAnimation(.easeInOut(duration: 1.4)) { glow = 0 }
            try? await Task.sleep(for: .milliseconds(1500))
            showGlow = false
        }
    }
}

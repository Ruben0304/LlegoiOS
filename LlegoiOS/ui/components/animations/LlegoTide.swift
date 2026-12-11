import SwiftUI

/// "Marea" de Llego: una ola del color de la sección que sube desde el borde inferior con una cresta luminosa
/// (el halo) y chispas. Todo se dibuja en un único `Canvas` con rellenos y trazos vectoriales: sin desenfoques,
/// máscaras ni capas rasterizadas, así que cuesta poco aunque se redibuje en cada fotograma.
struct LlegoTide: View, Animatable {
    /// 0 vacía, 1 cubre toda la pantalla. `Animatable`: SwiftUI interpola el nivel en cada fotograma.
    var level: CGFloat
    var accent: Color

    var animatableData: CGFloat {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 45, paused: level <= 0.001)) { timeline in
            Canvas { context, size in
                draw(&context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize, time t: Double) {
        let level = min(1, max(0, level))
        guard level > 0.001, size.width > 0 else { return }

        let deep = accent.mix(with: .black, by: 0.35)
        let light = accent.mix(with: .white, by: 0.45)
        // Con level 1 la cresta queda por encima de la pantalla y la ola es plana: cubre todo sin huecos.
        let base = size.height * (1 - level * 1.04)
        let amplitude = 16 * sin(level * .pi)
        let alpha = 0.55 + 0.45 * level

        func crest(_ x: CGFloat, lift: CGFloat = 0) -> CGFloat {
            let u = x / size.width * 2 * .pi
            return base - lift + amplitude * (0.6 * sin(u * 1.3 + t * 2.2) + 0.4 * sin(u * 2.7 - t * 1.6))
        }
        func area(lift: CGFloat) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height + 2))
            var x: CGFloat = 0
            while x <= size.width {
                path.addLine(to: CGPoint(x: x, y: crest(x, lift: lift)))
                x += 8
            }
            path.addLine(to: CGPoint(x: size.width, y: crest(size.width, lift: lift)))
            path.addLine(to: CGPoint(x: size.width, y: size.height + 2))
            path.closeSubpath()
            return path
        }

        // 1) Halo: la misma ola 120 pt más arriba, que se desvanece hacia lo alto. Va debajo del cuerpo.
        context.fill(
            area(lift: 120),
            with: .linearGradient(
                Gradient(colors: [accent.opacity(0), accent.opacity(0.5 * (1 - level * 0.4))]),
                startPoint: CGPoint(x: 0, y: base - 120 - amplitude),
                endPoint: CGPoint(x: 0, y: base)))

        // 2) Cuerpo: del tono profundo abajo al color de la sección en la cresta.
        context.fill(
            area(lift: 0),
            with: .linearGradient(
                Gradient(colors: [deep.opacity(alpha), accent.opacity(alpha * 0.92)]),
                startPoint: CGPoint(x: 0, y: size.height),
                endPoint: CGPoint(x: 0, y: base - amplitude)))

        // 3) Cresta luminosa: un trazo ancho suave y otro fino y claro encima.
        var line = Path()
        line.move(to: CGPoint(x: 0, y: crest(0)))
        var x: CGFloat = 8
        while x <= size.width {
            line.addLine(to: CGPoint(x: x, y: crest(x)))
            x += 8
        }
        let fade = 1 - pow(level, 3)
        context.stroke(line, with: .color(light.opacity(0.35 * fade)),
                       style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
        context.stroke(line, with: .color(.white.opacity(0.9 * fade)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

        // 4) Chispas que suben desde el fondo (mismo lenguaje que las partículas de la contraseña).
        let rise = size.height - base + 70
        for index in 0..<34 {
            let seed = Double(index) * 12.9898
            let a = Self.noise(seed), b = Self.noise(seed + 1.7), c = Self.noise(seed + 4.3)
            let speed = 0.12 + a * 0.22
            let phase = (t * speed + c).truncatingRemainder(dividingBy: 1)
            let px = a * size.width + sin(t * 1.3 + b * 9) * 12
            let py = size.height - phase * rise
            let radius = 1.2 + b * 2.2
            let opacity = sin(phase * .pi) * (0.55 + 0.4 * c)
            context.fill(
                Path(ellipseIn: CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)),
                with: .color((index.isMultiple(of: 3) ? Color.white : light).opacity(opacity)))
        }
    }

    /// Número pseudoaleatorio estable en 0...1: cada chispa conserva su sitio entre fotogramas.
    private static func noise(_ seed: Double) -> Double {
        let value = sin(seed * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }
}

/// Lo que se ve mientras se mantiene pulsado: la marea sube con el avance y un brillo suave marca el dedo.
struct LlegoTidePressEffect: View {
    /// 0...1, avance del mantenido.
    var progress: CGFloat
    var origin: CGPoint
    var accent: Color

    var body: some View {
        ZStack {
            LlegoTide(level: progress, accent: accent)
                // El mantenido avanza a saltos de 50 ms: interpolarlos hace que la ola suba continua.
                .animation(.linear(duration: 0.06), value: progress)

            Circle()
                .fill(RadialGradient(
                    colors: [accent.opacity(0.45), accent.opacity(0)],
                    center: .center, startRadius: 0, endRadius: 90))
                .frame(width: 180, height: 180)
                .scaleEffect(0.6 + 0.4 * progress)
                .opacity(Double(1 - progress))
                .position(origin)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Apertura de la IA: arranca con la marea cubriendo toda la pantalla (igual que el final del mantenido, sin
/// corte) y baja descubriendo la pantalla. Pensado para un `fullScreenCover` sin transición.
struct LlegoTideReveal<Content: View>: View {
    let accent: Color
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var level: CGFloat = 1
    @State private var showTide = true

    var body: some View {
        ZStack {
            content
            if showTide {
                LlegoTide(level: level, accent: accent)
            }
        }
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            showTide = false
            return
        }
        withAnimation(.easeInOut(duration: 1.0)) { level = 0 }
        Task {
            try? await Task.sleep(for: .milliseconds(1100))
            showTide = false
        }
    }
}

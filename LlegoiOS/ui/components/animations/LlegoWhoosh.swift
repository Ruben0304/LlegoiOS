import SwiftUI

/// Efecto "fuuum" de Llego: mantener pulsado carga (estelas que se arremolinan hacia el dedo sobre un túnel del color
/// de la sección) y al soltarse la pantalla aparece pequeña desde ese punto, crece despacio y acelera hasta llenarlo todo.
/// Solo transformaciones y trazos vectoriales: sin desenfoques ni máscaras, para que vaya fluido.
enum LlegoWhoosh {
    /// Lento al principio y cada vez más rápido: la curva es lo que hace que suene a "fuuuum".
    static let curve = Animation.timingCurve(0.7, 0, 0.9, 0.45, duration: 1.25)
    static let duration: Duration = .milliseconds(1250)

    static func tunnel(_ accent: Color) -> (center: Color, edge: Color) {
        (accent.mix(with: .black, by: 0.45), accent.mix(with: .black, by: 0.8))
    }

    /// Número pseudoaleatorio estable en 0...1: cada estela conserva su sitio entre fotogramas.
    static func noise(_ seed: Double) -> Double {
        let value = sin(seed * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }

    static var screenSize: CGSize {
        (UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds.size)
            ?? CGSize(width: 390, height: 844)
    }
}

/// Fondo en forma de túnel: más claro cerca de `origin`, casi negro en los bordes.
private struct LlegoWhooshTunnel: View {
    let origin: CGPoint
    let accent: Color

    var body: some View {
        let screen = LlegoWhoosh.screenSize
        let colors = LlegoWhoosh.tunnel(accent)
        Rectangle()
            .fill(RadialGradient(
                colors: [colors.center, colors.edge],
                center: UnitPoint(x: origin.x / screen.width, y: origin.y / screen.height),
                startRadius: 0, endRadius: max(screen.width, screen.height) * 0.9))
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Lo que se ve mientras se mantiene pulsado.
struct LlegoWhooshCharge: View {
    /// 0...1, avance del mantenido.
    var progress: CGFloat
    var origin: CGPoint
    var accent: Color

    var body: some View {
        let p = min(1, max(0, progress))
        ZStack {
            LlegoWhooshTunnel(origin: origin, accent: accent)
                .opacity(Double(smooth((p - 0.25) / 0.75)))

            // Estelas que se arremolinan hacia el dedo, más rápidas y largas cuanto más avanza el mantenido.
            TimelineView(.animation(minimumInterval: 1.0 / 45)) { timeline in
                Canvas { context, size in
                    drawLines(&context, size: size, time: timeline.date.timeIntervalSinceReferenceDate, p: p)
                }
            }
            .ignoresSafeArea()

            Circle()
                .fill(RadialGradient(
                    colors: [.white.opacity(0.9), accent.opacity(0.55), accent.opacity(0)],
                    center: .center, startRadius: 0, endRadius: 70))
                .frame(width: 140, height: 140)
                .scaleEffect(0.35 + 0.65 * p)
                .opacity(Double(0.25 + 0.75 * p))
                .position(origin)
        }
        // El mantenido avanza a saltos de 50 ms: interpolarlos hace que todo crezca de forma continua.
        .animation(.linear(duration: 0.06), value: progress)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func smooth(_ x: CGFloat) -> CGFloat {
        let c = min(1, max(0, x))
        return c * c * (3 - 2 * c)
    }

    private func drawLines(_ context: inout GraphicsContext, size: CGSize, time t: Double, p: CGFloat) {
        guard p > 0.02 else { return }
        let reach = hypot(size.width, size.height) * 0.6
        for index in 0..<46 {
            let seed = Double(index) * 7.31
            let a = LlegoWhoosh.noise(seed), b = LlegoWhoosh.noise(seed + 2.1), c = LlegoWhoosh.noise(seed + 5.7)
            let angle = a * 2 * .pi + t * 0.35 * (0.4 + p)  // el remolino gira cada vez más rápido
            let speed = (0.5 + b * 0.9) * (0.4 + 1.8 * p)
            let phase = (t * speed + c).truncatingRemainder(dividingBy: 1)
            let outer = reach * (1 - phase)
            let length = (30 + 140 * b) * p
            let inner = max(36, outer - length)
            guard outer > inner else { continue }
            let direction = CGPoint(x: cos(angle), y: sin(angle))
            var path = Path()
            path.move(to: CGPoint(x: origin.x + direction.x * outer, y: origin.y + direction.y * outer))
            path.addLine(to: CGPoint(x: origin.x + direction.x * inner, y: origin.y + direction.y * inner))
            context.stroke(path, with: .color((index.isMultiple(of: 4) ? Color.white : accent.mix(with: .white, by: 0.5))
                .opacity(Double(p) * sin(phase * .pi) * 0.8)),
                           style: StrokeStyle(lineWidth: 1 + 2 * b, lineCap: .round))
        }
    }
}

/// Apertura de la IA: arranca con el túnel de la carga (sin corte) y la pantalla surge pequeña desde `origin`,
/// creciendo cada vez más rápido hasta llenarlo todo. Pensado para un `fullScreenCover` sin transición.
struct LlegoWhooshReveal<Content: View>: View {
    let origin: CGPoint
    let accent: Color
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 0 = punto diminuto en `origin`, 1 = pantalla completa. La curva de la animación le da la aceleración.
    @State private var zoom: CGFloat = 0
    @State private var showEffects = true

    var body: some View {
        let screen = LlegoWhoosh.screenSize
        ZStack {
            if showEffects {
                LlegoWhooshTunnel(origin: origin, accent: accent)
            }
            content
                .clipShape(RoundedRectangle(cornerRadius: 52 * (1 - zoom), style: .continuous))
                .scaleEffect(0.04 + 0.96 * zoom,
                             anchor: UnitPoint(x: origin.x / screen.width, y: origin.y / screen.height))
                .opacity(min(1, Double(zoom) * 2.5))
            if showEffects {
                LlegoWhooshStreaks(zoom: zoom, origin: origin, accent: accent)
            }
        }
        .onAppear(perform: play)
    }

    private func play() {
        guard !reduceMotion else {
            zoom = 1
            showEffects = false
            return
        }
        withAnimation(LlegoWhoosh.curve) { zoom = 1 }
        Task {
            try? await Task.sleep(for: LlegoWhoosh.duration)
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()  // el golpe final del "fum"
            showEffects = false
        }
    }
}

/// Estelas que salen disparadas hacia fuera cuando la pantalla acelera; desaparecen justo al llegar al final.
/// `Animatable`: SwiftUI recalcula la intensidad en cada fotograma de la animación.
private struct LlegoWhooshStreaks: View, Animatable {
    var zoom: CGFloat
    let origin: CGPoint
    let accent: Color

    var animatableData: CGFloat {
        get { zoom }
        set { zoom = newValue }
    }

    var body: some View {
        Canvas { context, size in
            // La velocidad crece con el cuadrado del avance y se corta al llegar al final.
            let intensity = pow(zoom, 2) * (1 - min(1, max(0, (zoom - 0.9) / 0.1)))
            guard intensity > 0.01 else { return }
            let reach = hypot(size.width, size.height)
            let windowRadius = reach * 0.5 * (0.04 + 0.96 * zoom)
            for index in 0..<56 {
                let seed = Double(index) * 3.17
                let a = LlegoWhoosh.noise(seed), b = LlegoWhoosh.noise(seed + 1.3), c = LlegoWhoosh.noise(seed + 4.1)
                let angle = a * 2 * .pi
                let start = windowRadius * (0.85 + 0.3 * c)
                let end = start + (40 + 320 * b) * intensity
                let direction = CGPoint(x: cos(angle), y: sin(angle))
                var path = Path()
                path.move(to: CGPoint(x: origin.x + direction.x * start, y: origin.y + direction.y * start))
                path.addLine(to: CGPoint(x: origin.x + direction.x * end, y: origin.y + direction.y * end))
                context.stroke(path, with: .color((index.isMultiple(of: 3) ? Color.white : accent.mix(with: .white, by: 0.6))
                    .opacity(0.75 * Double(intensity))),
                               style: StrokeStyle(lineWidth: 1 + 2.5 * b, lineCap: .round))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

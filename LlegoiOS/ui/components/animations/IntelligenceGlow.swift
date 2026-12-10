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

/// Borde luminoso que recorre el contorno de la pantalla, con varias capas de desenfoque.
struct IntelligenceEdgeGlow: View {
    /// 0 apagado, 1 a plena intensidad.
    var intensity: CGFloat
    var cornerRadius: CGFloat = 54

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: intensity <= 0.001)) { timeline in
            let angle = Angle.degrees(
                (timeline.date.timeIntervalSinceReferenceDate * 80).truncatingRemainder(dividingBy: 360))
            let gradient = AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: angle)
            ZStack {
                layer(gradient, width: 3, blur: 0, opacity: 1)
                layer(gradient, width: 8, blur: 6, opacity: 0.85)
                layer(gradient, width: 18, blur: 16, opacity: 0.6)
                layer(gradient, width: 34, blur: 30, opacity: 0.4)
            }
            .opacity(Double(min(1, max(0, intensity))))
        }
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

            TimelineView(.animation) { timeline in
                let angle = Angle.degrees(
                    (timeline.date.timeIntervalSinceReferenceDate * 140).truncatingRemainder(dividingBy: 360))
                let size = 60 + 300 * progress
                ZStack {
                    Circle()
                        .fill(AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: angle))
                        .frame(width: size, height: size)
                        .blur(radius: 34)
                        .opacity(0.55 * Double(progress))
                    Circle()
                        .strokeBorder(
                            AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: -angle),
                            lineWidth: 3 + 3 * progress)
                        .frame(width: size * 0.55, height: size * 0.55)
                        .blur(radius: 2)
                        .opacity(Double(progress))
                }
                .position(origin)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Muestra su contenido con una expansión circular desde `origin` (coordenadas de pantalla): el frente de la
/// onda lleva un anillo arcoíris y, al terminar, el borde de la pantalla se apaga poco a poco.
/// Pensado para un `fullScreenCover` sin transición y con `presentationBackground(.clear)`:
/// fuera del círculo se sigue viendo la pantalla de debajo.
struct IntelligenceReveal<Content: View>: View {
    let origin: CGPoint
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var radius: CGFloat = 0
    @State private var edge: CGFloat = 0
    @State private var finished = false

    var body: some View {
        GeometryReader { proxy in
            let screen = proxy.size
            let farthest = hypot(max(origin.x, screen.width - origin.x), max(origin.y, screen.height - origin.y))
            let diameter = max(1, 2 * farthest * radius)

            ZStack {
                content
                    .mask {
                        // Sin máscara una vez abierto del todo: no tiene sentido seguir recortando.
                        if finished {
                            Rectangle()
                        } else {
                            Circle()
                                .fill(.black)
                                .frame(width: diameter, height: diameter)
                                .blur(radius: 10)
                                .position(origin)
                                .frame(width: screen.width, height: screen.height)
                        }
                    }

                if !finished {
                    wavefront(diameter: diameter)
                }
                IntelligenceEdgeGlow(intensity: edge)
            }
            .frame(width: screen.width, height: screen.height)
        }
        .ignoresSafeArea()
        .onAppear(perform: play)
    }

    private func wavefront(diameter: CGFloat) -> some View {
        TimelineView(.animation) { timeline in
            let angle = Angle.degrees(
                (timeline.date.timeIntervalSinceReferenceDate * 220).truncatingRemainder(dividingBy: 360))
            let gradient = AngularGradient(colors: IntelligencePalette.loop, center: .center, angle: angle)
            ZStack {
                Circle().strokeBorder(gradient, lineWidth: 26).blur(radius: 22).opacity(0.75)
                Circle().strokeBorder(gradient, lineWidth: 6).blur(radius: 3)
            }
            .frame(width: diameter, height: diameter)
            .position(origin)
            // El anillo se desvanece al llegar a los bordes.
            .opacity(Double(max(0, 1 - pow(radius, 3))))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func play() {
        guard !reduceMotion else {
            radius = 1
            finished = true
            return
        }
        withAnimation(.easeInOut(duration: 0.85)) { radius = 1 }
        withAnimation(.easeOut(duration: 0.35)) { edge = 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            finished = true
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(.easeInOut(duration: 1.4)) { edge = 0 }
        }
    }
}

import SwiftUI

/// Color de acento elegido en Ajustes.
@MainActor var taskAccent: Color { Settings.shared.accent }

/// Animaciones de la isla. El rebote sale de Ajustes: 0 = seco, 1 = muy elástico.
@MainActor
enum Motion {
    private static var bounce: Double { Settings.shared.v.bounce }
    /// Abrir: muelle con rebote, como la Dynamic Island.
    static var open: Animation { .spring(response: 0.46, dampingFraction: 0.9 - 0.4 * bounce) }
    /// Cerrar: más seco, para que no moleste.
    static var close: Animation { .spring(response: 0.36, dampingFraction: 0.84) }
    /// Aviso: sale con un bote más marcado.
    static var peek: Animation { .spring(response: 0.5, dampingFraction: 0.84 - 0.4 * bounce) }
    /// Filas que entran, salen o cambian de sitio.
    static var row: Animation { .spring(response: 0.38, dampingFraction: 0.92 - 0.33 * bounce) }
    static var quick: Animation { .spring(response: 0.24, dampingFraction: 0.6) }
}

/// Silueta de la isla: cuelga del borde superior con dos «orejas» curvas hacia
/// fuera arriba y esquinas redondeadas abajo. Los dos radios se animan.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let t = max(0, min(topRadius, rect.height / 2))
        let b = max(0, min(bottomRadius, rect.height - t, (rect.width - 2 * t) / 2))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY + t),
                       control: CGPoint(x: rect.minX + t, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + t, y: rect.maxY - b))
        p.addArc(tangent1End: CGPoint(x: rect.minX + t, y: rect.maxY),
                 tangent2End: CGPoint(x: rect.minX + t + b, y: rect.maxY), radius: b)
        p.addLine(to: CGPoint(x: rect.maxX - t - b, y: rect.maxY))
        p.addArc(tangent1End: CGPoint(x: rect.maxX - t, y: rect.maxY),
                 tangent2End: CGPoint(x: rect.maxX - t, y: rect.maxY - b), radius: b)
        p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY + t))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                       control: CGPoint(x: rect.maxX - t, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: Transiciones

private struct BlurFade: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .opacity(active ? 0 : 1)
            .blur(radius: active ? 8 : 0)
            .scaleEffect(active ? 0.9 : 1)
    }
}

extension AnyTransition {
    /// Aparece enfocándose y creciendo un poco; desaparece al revés.
    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(active: true), identity: BlurFade(active: false))
    }
}

/// Entrada escalonada: cada bloque cae desde arriba un instante después del anterior.
private struct Stagger: ViewModifier {
    let index: Int
    let shown: Bool
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : -14)
            .scaleEffect(shown ? 1 : 0.94, anchor: .top)
            .blur(radius: shown ? 0 : 6)
            .animation(.spring(response: 0.44, dampingFraction: 0.7).delay(0.06 + Double(index) * 0.06), value: shown)
    }
}

extension View {
    func stagger(_ index: Int, shown: Bool) -> some View { modifier(Stagger(index: index, shown: shown)) }
}

// MARK: Botones

/// Se encoge al pulsar y vuelve con un bote.
struct SquishButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.84
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.5), value: configuration.isPressed)
    }
}

// MARK: Barra deslizante

/// Barra fina que engorda al pasar el ratón o arrastrar. `value` va de 0 a 1.
struct IslandSlider: View {
    var value: Double
    var tint: Color
    var thickness: CGFloat = 5
    /// (valor, terminado): se llama al arrastrar y, con `true`, al soltar.
    var onChange: (Double, Bool) -> Void

    @State private var dragging = false
    @State private var hovering = false

    var body: some View {
        GeometryReader { geo in
            let active = dragging || hovering
            let h = active ? thickness + 4 : thickness
            let fraction = min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(active ? 0.2 : 0.14))
                Capsule().fill(tint)
                    .frame(width: max(h, geo.size.width * fraction))
                    .shadow(color: tint.opacity(active ? 0.6 : 0), radius: 5)
            }
            .frame(height: h)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        dragging = true
                        onChange(min(max(g.location.x / geo.size.width, 0), 1), false)
                    }
                    .onEnded { g in
                        dragging = false
                        onChange(min(max(g.location.x / geo.size.width, 0), 1), true)
                    }
            )
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: active)
        }
        .frame(height: 18)
    }
}

// MARK: Varios

struct SectionTitle: View {
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .kerning(0.9)
            .foregroundStyle(.white.opacity(0.45))
    }
}

struct EmptyNote: View {
    let symbol: String
    let text: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .light))
                .foregroundStyle(.white.opacity(0.22))
            Text(text)
                .font(.system(size: 11.5, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.35))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 12)
    }
}

/// Carátula con esquinas redondeadas; si no hay, un degradado con una nota.
struct ArtworkView: View {
    let image: NSImage?
    let tint: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                    .id(ObjectIdentifier(image))
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            } else {
                ZStack {
                    LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.06)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.38, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.45))
                }
                .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 0.5)
        )
        .animation(.spring(response: 0.45, dampingFraction: 0.68), value: image)
    }
}

func formatTime(_ seconds: Double) -> String {
    let s = Int(max(seconds, 0).rounded(.down))
    return "\(s / 60):" + String(format: "%02d", s % 60)
}

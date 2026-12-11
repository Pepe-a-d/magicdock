import AppKit

/// Medidas de la isla en una pantalla concreta.
struct IslandGeometry: Equatable {
    var hasNotch: Bool
    /// Ancho del notch (0 si no hay).
    var notchWidth: CGFloat
    /// Alto de la franja superior: el notch, o la barra de menús si no hay notch.
    var topInset: CGFloat

    static let expandedWidth: CGFloat = 640
    static let columnsHeight: CGFloat = 190
    static let margin: CGFloat = 44          // aire para la sombra y el rebote
    static let maxBody: CGFloat = 8 + 112 + 12 + 48 + 12 + 1 + 12 + 190 + 16

    /// Tamaño en reposo. Con notch, la isla es el propio notch y solo le salen
    /// «alas» a los lados cuando hay algo que enseñar.
    func collapsedSize(wing: CGFloat) -> CGSize {
        if hasNotch { return CGSize(width: notchWidth + wing * 2, height: topInset) }
        return CGSize(width: 110 + wing * 2, height: topInset)
    }

    /// Tamaño de un aviso. Pequeño: solo alas anchas. Normal y grande: pastilla bajo el notch.
    func noticeSize(_ size: IslandSize) -> CGSize {
        switch size {
        case .small: return CGSize(width: hasNotch ? notchWidth + 2 * 104 : 300, height: topInset)
        case .normal: return CGSize(width: max(notchWidth + 170, 350), height: topInset + 54)
        case .large: return CGSize(width: max(notchWidth + 270, 450), height: topInset + 84)
        }
    }

    /// Zona que despierta la isla cuando llevas archivos arrastrando.
    var dropZone: CGSize { CGSize(width: max(notchWidth + 220, 400), height: topInset + 70) }

    /// Tamaño fijo de la ventana transparente que contiene la isla.
    var panelSize: CGSize {
        CGSize(width: Self.expandedWidth + Self.margin * 2, height: topInset + Self.maxBody + Self.margin)
    }

    static func make(for screen: NSScreen) -> IslandGeometry {
        let simulateNoNotch = ProcessInfo.processInfo.environment["MAGICDOCK_SIN_NOTCH"] != nil
        let inset = screen.safeAreaInsets.top
        if !simulateNoNotch, inset > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return IslandGeometry(hasNotch: true, notchWidth: width, topInset: inset)
        }
        var bar = screen.frame.maxY - screen.visibleFrame.maxY
        if bar < 20 || bar > 60 { bar = 25 }   // barra de menús oculta o valor raro
        if simulateNoNotch { bar = 25 }
        return IslandGeometry(hasNotch: false, notchWidth: 0, topInset: bar)
    }
}

extension NSScreen {
    /// La pantalla donde vive la isla: la que tiene notch o, si no, la principal.
    static var islandScreen: NSScreen? {
        screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? screens.first
    }
}

/// Qué bloques tiene la isla desplegada y cuánto mide cada uno. Sale de los
/// ajustes: cada función ocupa más o menos según su tamaño, o nada si está apagada.
struct IslandLayout: Equatable {
    var musicSize: IslandSize?
    var music: CGFloat = 0
    var strip: CGFloat = 0
    var columns: [Feature] = []
    var widths: [CGFloat] = []
    var divider = false
    var empty = false
    var size: CGSize = .zero

    static func make(geo: IslandGeometry, settings s: SettingsData, hasPlayer: Bool,
                     shelfVisible: Bool, hasDisks: Bool) -> IslandLayout {
        var l = IslandLayout()
        if s.isOn(.music) {
            let size = s.size(.music)
            if hasPlayer {
                l.musicSize = size
                l.music = size == .large ? 112 : size == .normal ? 58 : 36
            } else if size != .small {
                l.music = 46
            }
        }
        var stripSizes: [IslandSize] = []
        if s.isOn(.timer) { stripSizes.append(s.size(.timer)) }
        if s.isOn(.system) { stripSizes.append(s.size(.system)) }
        if s.isOn(.disks) && hasDisks { stripSizes.append(.small) }
        if !stripSizes.isEmpty {
            l.strip = stripSizes.contains(.large) ? 48 : stripSizes.contains(.normal) ? 36 : 28
        }
        if s.isOn(.tasks) { l.columns.append(.tasks) }
        if s.isOn(.clipboard) { l.columns.append(.clipboard) }
        if s.isOn(.shelf) && shelfVisible { l.columns.append(.shelf) }
        if !l.columns.isEmpty {
            let weights = l.columns.map { f -> CGFloat in
                switch s.size(f) { case .small: return 0.62; case .normal: return 1; case .large: return 1.55 }
            }
            let inner = IslandGeometry.expandedWidth - 44 - CGFloat(l.columns.count - 1) * 33
            let total = weights.reduce(0, +)
            l.widths = weights.map { (inner * $0 / total).rounded(.down) }
        }
        var blocks: [CGFloat] = []
        if l.music > 0 { blocks.append(l.music) }
        if l.strip > 0 { blocks.append(l.strip) }
        if !l.columns.isEmpty {
            if !blocks.isEmpty { l.divider = true; blocks.append(1) }
            blocks.append(IslandGeometry.columnsHeight)
        }
        if blocks.isEmpty { l.empty = true; blocks.append(40) }
        let body = 8 + blocks.reduce(0, +) + 12 * CGFloat(blocks.count - 1) + 16
        l.size = CGSize(width: IslandGeometry.expandedWidth, height: geo.topInset + body)
        return l
    }
}

/// Lo que se ve junto al notch en reposo.
enum RestItem: Identifiable, Equatable {
    case tasks(Int), timer, shelf(Int)
    case privacy(mic: Bool, camera: Bool), download(Double?), charging, music

    var id: String {
        switch self {
        case .tasks: return "tasks"
        case .timer: return "timer"
        case .shelf: return "shelf"
        case .privacy: return "privacy"
        case .download: return "download"
        case .charging: return "charging"
        case .music: return "music"
        }
    }

    var width: CGFloat {
        switch self {
        case .tasks(let n): return n > 9 ? 36 : 30
        case .timer: return 38
        case .shelf(let n): return n > 9 ? 36 : 30
        case .privacy(let mic, let camera): return mic && camera ? 20 : 9
        case .download: return 15
        case .charging: return 11
        case .music: return 18
        }
    }
}

struct RestLayout: Equatable {
    var left: [RestItem] = []
    var right: [RestItem] = []

    static let spacing: CGFloat = 7
    static let padding: CGFloat = 10

    private func width(_ items: [RestItem]) -> CGFloat {
        guard !items.isEmpty else { return 0 }
        return items.map(\.width).reduce(0, +) + Self.spacing * CGFloat(items.count - 1) + Self.padding * 2
    }

    /// Las dos alas miden lo mismo, para que el notch quede centrado.
    var wing: CGFloat { max(width(left), width(right)) }
}

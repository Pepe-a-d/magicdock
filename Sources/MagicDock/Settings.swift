import SwiftUI

/// Entorno de ejecución y ganchos de prueba.
enum Env {
    static let vars = ProcessInfo.processInfo.environment
    /// En pruebas (MAGICDOCK_DATOS) no se tocan los datos reales ni se piden permisos.
    static var testing: Bool { vars["MAGICDOCK_DATOS"] != nil }

    static let dataDir: URL = {
        let dir: URL
        if let custom = vars["MAGICDOCK_DATOS"] {
            dir = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MagicDock", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func log(_ text: @autoclosure () -> String) {
        guard vars["MAGICDOCK_REGISTRO"] != nil else { return }
        FileHandle.standardError.write((text() + "\n").data(using: .utf8)!)
    }
}

/// Cuánto sitio ocupa una función dentro de la isla.
enum IslandSize: String, Codable, CaseIterable, Identifiable {
    case small, normal, large
    var id: String { rawValue }
    var label: String {
        switch self {
        case .small: return tr("Pequeño")
        case .normal: return tr("Normal")
        case .large: return tr("Grande")
        }
    }
}

enum Feature: String, CaseIterable, Codable, Identifiable {
    case music, tasks, clipboard, shelf, timer, system
    case battery, volume, bluetooth, downloads, privacy, disks, screenshot, network, lock
    var id: String { rawValue }

    /// Las que viven en la isla desplegada; el resto son avisos e indicadores.
    var isSection: Bool {
        switch self {
        case .music, .tasks, .clipboard, .shelf, .timer, .system: return true
        default: return false
        }
    }

    var name: String {
        switch self {
        case .music: return tr("Música")
        case .tasks: return tr("Tareas")
        case .clipboard: return tr("Portapapeles")
        case .shelf: return tr("Bandeja de archivos")
        case .timer: return tr("Temporizador")
        case .system: return tr("Uso del Mac")
        case .battery: return tr("Batería y carga")
        case .volume: return tr("Volumen y brillo")
        case .bluetooth: return tr("AirPods y Bluetooth")
        case .downloads: return tr("Descargas")
        case .privacy: return tr("Micrófono y cámara")
        case .disks: return tr("Discos y USB")
        case .screenshot: return tr("Capturas de pantalla")
        case .network: return tr("Cambio de red")
        case .lock: return tr("Desbloqueo")
        }
    }

    var detail: String {
        switch self {
        case .music: return tr("Canción, carátula y controles; aviso al cambiar de canción")
        case .tasks: return tr("Lista rápida de pendientes")
        case .clipboard: return tr("Últimos textos copiados")
        case .shelf: return tr("Suelta archivos en el notch y sácalos después")
        case .timer: return tr("Cuenta atrás visible junto al notch")
        case .system: return tr("Procesador, memoria y espacio libre; aviso si el disco se llena")
        case .battery: return tr("Aviso al enchufar, desenchufar y con batería baja")
        case .volume: return tr("Nivel al cambiar el volumen o el brillo")
        case .bluetooth: return tr("Aviso al conectar o desconectar un dispositivo")
        case .downloads: return tr("Progreso en reposo y aviso al terminar")
        case .privacy: return tr("Punto naranja (micro) o verde (cámara) cuando están en uso")
        case .disks: return tr("Aviso al conectar un disco, con botón de expulsar")
        case .screenshot: return tr("Miniatura para arrastrar o copiar la captura")
        case .network: return tr("Aviso al perder o recuperar la conexión")
        case .lock: return tr("Animación de candado al desbloquear el Mac")
        }
    }

    var symbol: String {
        switch self {
        case .music: return "music.note"
        case .tasks: return "checklist"
        case .clipboard: return "doc.on.clipboard"
        case .shelf: return "tray.full"
        case .timer: return "timer"
        case .system: return "cpu"
        case .battery: return "battery.75percent"
        case .volume: return "speaker.wave.2.fill"
        case .bluetooth: return "airpodspro"
        case .downloads: return "arrow.down.circle"
        case .privacy: return "mic.fill"
        case .disks: return "externaldrive"
        case .screenshot: return "camera.viewfinder"
        case .network: return "wifi"
        case .lock: return "lock.open"
        }
    }

    var defaultSize: IslandSize {
        switch self {
        case .music: return .large
        case .system, .network, .lock: return .small
        default: return .normal
        }
    }
}

struct FeatureConfig: Codable, Equatable {
    var enabled = true
    var size: IslandSize = .normal
}

struct SettingsData: Codable, Equatable {
    var features: [String: FeatureConfig] = [:]
    var noticeDuration = 2.8
    var hoverDelay = 0.09
    var timerSound = true
    var hideSystemHUD = true
    /// "auto", "es", "en" o "it".
    var language = "auto"
    var accentHex = "FFA84D"
    var bounce = 0.6            // 0 = sin rebote, 1 = mucho
    var tintFromArtwork = true
    var lowBattery = 20
    var minFreeGB = 5.0
    var timerPresets = [5, 15, 25]

    init() {}

    // Tolera archivos de versiones anteriores: lo que falte toma su valor por defecto.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = SettingsData()
        features = try c.decodeIfPresent([String: FeatureConfig].self, forKey: .features) ?? d.features
        noticeDuration = try c.decodeIfPresent(Double.self, forKey: .noticeDuration) ?? d.noticeDuration
        hoverDelay = try c.decodeIfPresent(Double.self, forKey: .hoverDelay) ?? d.hoverDelay
        timerSound = try c.decodeIfPresent(Bool.self, forKey: .timerSound) ?? d.timerSound
        hideSystemHUD = try c.decodeIfPresent(Bool.self, forKey: .hideSystemHUD) ?? d.hideSystemHUD
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? d.language
        accentHex = try c.decodeIfPresent(String.self, forKey: .accentHex) ?? d.accentHex
        bounce = try c.decodeIfPresent(Double.self, forKey: .bounce) ?? d.bounce
        tintFromArtwork = try c.decodeIfPresent(Bool.self, forKey: .tintFromArtwork) ?? d.tintFromArtwork
        lowBattery = try c.decodeIfPresent(Int.self, forKey: .lowBattery) ?? d.lowBattery
        minFreeGB = try c.decodeIfPresent(Double.self, forKey: .minFreeGB) ?? d.minFreeGB
        timerPresets = try c.decodeIfPresent([Int].self, forKey: .timerPresets) ?? d.timerPresets
        if timerPresets.count != 3 { timerPresets = d.timerPresets }
    }

    func config(_ f: Feature) -> FeatureConfig {
        features[f.rawValue] ?? FeatureConfig(enabled: true, size: f.defaultSize)
    }
    func isOn(_ f: Feature) -> Bool { config(f).enabled }
    func size(_ f: Feature) -> IslandSize { config(f).size }
}

/// Ajustes del usuario. Se guardan al cambiar y se aplican al momento.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()
    private let fileURL = Env.dataDir.appendingPathComponent("ajustes.json")

    @Published var v: SettingsData {
        didSet {
            Lang.code = Lang.resolve(v.language)
            guard v != oldValue, let data = try? JSONEncoder().encode(v) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private init() {
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(SettingsData.self, from: data) {
            v = saved
        } else {
            v = SettingsData()
        }
        Lang.code = Lang.resolve(v.language)
    }

    var accent: Color { Color(hex: v.accentHex) ?? Color(red: 1.0, green: 0.66, blue: 0.30) }

    func isOn(_ f: Feature) -> Bool { v.isOn(f) }
    func size(_ f: Feature) -> IslandSize { v.size(f) }

    func setEnabled(_ f: Feature, _ on: Bool) {
        var c = v.config(f)
        c.enabled = on
        v.features[f.rawValue] = c
    }

    func setSize(_ f: Feature, _ size: IslandSize) {
        var c = v.config(f)
        c.size = size
        v.features[f.rawValue] = c
    }
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "FFA84D" }
        return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

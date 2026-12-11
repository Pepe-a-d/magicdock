import AppKit
import SwiftUI

/// Ventana de Ajustes. Es una ventana normal: al abrirla, MagicDock sí pasa al frente.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let nav = SettingsNav()
    var keys: MediaKeys!

    func show(tab: Int? = nil) {
        if let tab { nav.tab = tab }
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 620),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = tr("Ajustes de MagicDock")
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(nav: nav, keys: keys))
            w.center()
            window = w
        }
        window?.title = tr("Ajustes de MagicDock")
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

@MainActor
final class SettingsNav: ObservableObject {
    @Published var tab = 0
}

struct SettingsView: View {
    @ObservedObject var nav: SettingsNav
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var login = LoginItem.shared
    @ObservedObject var keys: MediaKeys

    var body: some View {
        TabView(selection: $nav.tab) {
            features.tabItem { Label(tr("Funciones"), systemImage: "square.grid.2x2") }.tag(0)
            behaviour.tabItem { Label(tr("Comportamiento"), systemImage: "cursorarrow.motionlines") }.tag(1)
            appearance.tabItem { Label(tr("Aspecto"), systemImage: "paintpalette") }.tag(2)
            thresholds.tabItem { Label(tr("Umbrales"), systemImage: "gauge.with.dots.needle.33percent") }.tag(3)
        }
        .padding(.top, 8)
        .frame(width: 640, height: 620)
        // Al cambiar de idioma se vuelve a montar todo con los textos nuevos.
        .id(Lang.resolve(settings.v.language))
        .onChange(of: settings.v.language) { _, _ in NSApp.windows.first { $0.contentView is NSHostingView<SettingsView> }?.title = tr("Ajustes de MagicDock") }
    }

    // MARK: Funciones

    private var features: some View {
        Form {
            Section {
                ForEach(Feature.allCases.filter(\.isSection)) { FeatureRow(feature: $0, settings: settings) }
            } header: {
                Text(tr("En la isla desplegada"))
            } footer: {
                Text(tr("El tamaño decide cuánto sitio ocupa cada sección: las grandes se ven más anchas o más altas, las pequeñas se quedan en una línea. Apagada, la sección desaparece."))
            }
            Section {
                ForEach(Feature.allCases.filter { !$0.isSection }) { FeatureRow(feature: $0, settings: settings) }
            } header: {
                Text(tr("Avisos e indicadores junto al notch"))
            } footer: {
                Text(tr("Pequeño: el aviso solo ensancha las alas del notch. Normal: baja una pastilla. Grande: una pastilla más ancha y alta. Bluetooth, Descargas y Capturas piden permiso a macOS la primera vez."))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Comportamiento

    private var behaviour: some View {
        Form {
            Section(tr("Avisos")) {
                LabeledSlider(title: tr("Duración de los avisos"), value: bind(\.noticeDuration), range: 1.5...8, step: 0.5,
                              text: Lang.number(String(format: "%.1f s", settings.v.noticeDuration)))
                Toggle(tr("Sonido al terminar el temporizador"), isOn: bind(\.timerSound))
            }
            Section {
                Toggle(tr("Ocultar el indicador de volumen y brillo de macOS"), isOn: bind(\.hideSystemHUD))
                if settings.v.hideSystemHUD {
                    HStack {
                        Image(systemName: keys.active ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(keys.active ? .green : .orange)
                        Text(keys.active ? tr("Activo: solo sale el aviso de MagicDock.")
                             : !settings.isOn(.volume) ? tr("La función «Volumen y brillo» está apagada: sale el indicador de macOS.")
                             : tr("Falta el permiso de Accesibilidad. Hasta que lo des, sale el indicador de macOS."))
                            .font(.callout)
                        Spacer()
                        if !keys.trusted {
                            Button(tr("Dar permiso…")) { keys.requestPermission(); keys.openAccessibilitySettings() }
                        }
                    }
                }
            } header: {
                Text(tr("Indicadores del sistema"))
            } footer: {
                Text(tr("MagicDock recoge las teclas de volumen y brillo y hace el cambio él mismo. Con Opción pulsada las teclas siguen siendo de macOS."))
            }
            Section {
                LabeledSlider(title: tr("Espera antes de abrirse con el ratón"), value: bind(\.hoverDelay), range: 0...0.6, step: 0.05,
                              text: settings.v.hoverDelay < 0.01 ? tr("Al instante") : Lang.number(String(format: "%.2f s", settings.v.hoverDelay)))
            } header: {
                Text(tr("Abrir la isla"))
            } footer: {
                Text(tr("Con más espera, la isla no se abre si el ratón solo pasa por el notch de camino a un menú."))
            }
            Section(tr("Inicio")) {
                Toggle(tr("Abrir MagicDock al iniciar sesión"), isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Aspecto

    private static let swatches = ["FFA84D", "FF5E5B", "FF6FB5", "B98CFF", "5AA9FF", "45D6C4", "6BDB6B", "FFD84D", "F2F2F2"]

    private var appearance: some View {
        Form {
            Section(tr("Idioma")) {
                Picker(tr("Idioma de MagicDock"), selection: bind(\.language)) {
                    Text(tr("Automático (el del Mac)")).tag("auto")
                    ForEach(Lang.choices, id: \.code) { Text($0.name).tag($0.code) }
                }
            }
            Section {
                HStack(spacing: 10) {
                    ForEach(Self.swatches, id: \.self) { hex in
                        Button {
                            settings.v.accentHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex) ?? .orange)
                                .frame(width: 26, height: 26)
                                .overlay(Circle().strokeBorder(.primary, lineWidth: settings.v.accentHex == hex ? 2.5 : 0).padding(-4))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Text(tr("Otro")).foregroundStyle(.secondary)
                    ColorPicker(tr("Otro"), selection: Binding(get: { settings.accent }, set: { settings.v.accentHex = $0.hex }),
                                supportsOpacity: false)
                        .labelsHidden()
                        .frame(width: 44)
                }
                .padding(.vertical, 4)
            } header: {
                Text(tr("Color de acento"))
            } footer: {
                Text(tr("Se usa en las tareas, el temporizador, el portapapeles y la música cuando no hay carátula."))
            }
            Section(tr("Música")) {
                Toggle(tr("Teñir la isla con el color de la carátula"), isOn: bind(\.tintFromArtwork))
            }
            Section {
                LabeledSlider(title: tr("Rebote de las animaciones"), value: bind(\.bounce), range: 0...1, step: 0.1,
                              text: settings.v.bounce < 0.05 ? tr("Sin rebote") : settings.v.bounce < 0.45 ? tr("Suave") : settings.v.bounce < 0.8 ? tr("Marcado") : tr("Muy elástico"))
            } header: {
                Text(tr("Movimiento"))
            } footer: {
                Text(tr("Afecta a cómo se abre la isla, a los avisos y a las filas que entran y salen."))
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Umbrales

    private var thresholds: some View {
        Form {
            Section(tr("Batería")) {
                Stepper(tr("Avisar de batería baja al %d %%", settings.v.lowBattery), value: bind(\.lowBattery), in: 5...50, step: 5)
            }
            Section(tr("Disco")) {
                Stepper(tr("Avisar cuando queden menos de %d GB libres", Int(settings.v.minFreeGB)),
                        value: bind(\.minFreeGB), in: 1...100, step: 1)
            }
            Section {
                ForEach(0..<3, id: \.self) { i in
                    Stepper(tr("Botón %d: %d min", i + 1, settings.v.timerPresets[i]),
                            value: Binding(get: { settings.v.timerPresets[i] }, set: { settings.v.timerPresets[i] = $0 }),
                            in: 1...180)
                }
            } header: {
                Text(tr("Temporizador"))
            } footer: {
                Text(tr("Son los tres botones de duración que salen en la isla."))
            }
        }
        .formStyle(.grouped)
    }

    private func bind<T>(_ keyPath: WritableKeyPath<SettingsData, T>) -> Binding<T> {
        Binding(get: { settings.v[keyPath: keyPath] }, set: { settings.v[keyPath: keyPath] = $0 })
    }
}

private struct FeatureRow: View {
    let feature: Feature
    @ObservedObject var settings: Settings

    var body: some View {
        let on = settings.isOn(feature)
        HStack(spacing: 12) {
            Image(systemName: feature.symbol)
                .font(.system(size: 15))
                .frame(width: 26)
                .foregroundStyle(on ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(feature.name)
                Text(feature.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Picker(tr("Tamaño"), selection: Binding(get: { settings.size(feature) }, set: { settings.setSize(feature, $0) })) {
                ForEach(IslandSize.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .frame(width: 104)
            .disabled(!on)
            Toggle(tr("Activada"), isOn: Binding(get: { on }, set: { settings.setEnabled(feature, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(.vertical, 1)
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Text(text).foregroundStyle(.secondary).monospacedDigit()
            }
            Slider(value: $value, in: range, step: step)
        }
    }
}

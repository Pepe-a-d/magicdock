import Foundation
import ServiceManagement

/// Abrir MagicDock al iniciar sesión. Usa el sistema de macOS, así que también
/// aparece (y se puede quitar) en Ajustes del Sistema > General > Ítems de inicio.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled

    /// La primera vez que la app se abre desde una carpeta de Aplicaciones se
    /// apunta sola. Solo una vez: si luego lo desactivas, no vuelve a activarse.
    func enableOnFirstRun() {
        let path = Bundle.main.bundlePath
        let installed = path.hasPrefix("/Applications/") || path.hasPrefix(NSHomeDirectory() + "/Applications/")
        let key = "arranqueAlInicioConfigurado"
        if installed && !UserDefaults.standard.bool(forKey: key) {
            UserDefaults.standard.set(true, forKey: key)
            set(true)
        }
        if ProcessInfo.processInfo.environment["MAGICDOCK_REGISTRO"] != nil {
            FileHandle.standardError.write("arranque al inicio: \(enabled) (estado \(SMAppService.mainApp.status.rawValue))\n".data(using: .utf8)!)
        }
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            FileHandle.standardError.write("arranque al inicio: error \(error.localizedDescription)\n".data(using: .utf8)!)
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}

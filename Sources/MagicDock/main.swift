import AppKit

// MagicDock: una isla flotante pegada al borde superior de la pantalla.
// No tiene icono en el Dock ni sale en Cmd+Tab (app «accessory»).

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: IslandController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = IslandController()
        self.controller = controller
        controller.start()
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

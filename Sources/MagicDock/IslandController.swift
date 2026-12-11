import AppKit
import SwiftUI
import Combine

/// Estado visual compartido entre la ventana y la vista.
@MainActor
final class IslandState: ObservableObject {
    enum Mode { case collapsed, peek, expanded }
    @Published var mode: Mode = .collapsed
    @Published var draft = ""
    /// Hay un arrastre en curso (barra de progreso o volumen): no cerrar.
    @Published var interacting = false
    var expanded: Bool { mode == .expanded }
    /// Pide el teclado para la isla (al hacer clic en «Nueva tarea…»).
    var requestKey: () -> Void = {}
    @Published var geometry = IslandGeometry(hasNotch: false, notchWidth: 0, topInset: 25)
}

/// Todas las piezas de la app, para pasarlas juntas a las vistas.
@MainActor
final class Hub {
    let settings = Settings.shared
    let state = IslandState()
    let notices = NoticeCenter.shared
    let tasks = TaskStore()
    let music = MusicMonitor()
    let clipboard = ClipboardMonitor()
    let shelf = ShelfStore()
    let timer = TimerStore()
    let power = PowerMonitor()
    let hud = HUDMonitor()
    let bluetooth = BluetoothMonitor()
    let downloads = DownloadsMonitor()
    let privacy = PrivacyMonitor()
    let disks = DiskMonitor()
    let system = SystemMonitor()
    let screenshots = ScreenshotMonitor()
    let network = NetworkMonitor()
    let lock = LockMonitor()
    let mediaKeys = MediaKeys()
    var openSettings: () -> Void = {}

    /// Indicadores junto al notch en reposo, según lo que esté pasando y lo activado.
    func restLayout() -> RestLayout {
        var r = RestLayout()
        if settings.isOn(.tasks), tasks.pendingCount > 0 { r.left.append(.tasks(tasks.pendingCount)) }
        if settings.isOn(.timer), timer.active { r.left.append(.timer) }
        if settings.isOn(.shelf), !shelf.items.isEmpty { r.left.append(.shelf(shelf.items.count)) }
        if settings.isOn(.privacy), privacy.micInUse || privacy.cameraInUse {
            r.right.append(.privacy(mic: privacy.micInUse, camera: privacy.cameraInUse))
        }
        if settings.isOn(.downloads), downloads.count > 0 { r.right.append(.download(downloads.fraction)) }
        if settings.isOn(.battery), power.showsBolt { r.right.append(.charging) }
        if settings.isOn(.music), music.isPlaying { r.right.append(.music) }
        return r
    }

    func layout() -> IslandLayout {
        IslandLayout.make(geo: state.geometry, settings: settings.v, hasPlayer: music.player != nil,
                          shelfVisible: shelf.dragActive || !shelf.items.isEmpty, hasDisks: !disks.volumes.isEmpty)
    }
}

/// Ventana sin bordes que puede recibir teclado sin activar la app:
/// la app que estabas usando sigue siendo la activa.
final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor
final class IslandController: NSObject, NSWindowDelegate {
    let hub = Hub()
    private var state: IslandState { hub.state }

    private var panel: IslandPanel!
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?
    private var subscriptions: Set<AnyCancellable> = []
    private var monitors: [Any] = []
    private var timer: Timer?
    private var tick = 0
    private var forcedOpen = Env.vars["MAGICDOCK_EXPANDIDA"] != nil
    private var forcedDrag = false
    private var peekHeld = false
    private var dragLogCount = -1
    private var lastEvaluation: CFAbsoluteTime = 0
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var idleDragCount = NSPasteboard(name: .drag).changeCount
    private let settingsWindow = SettingsWindow()

    func start() {
        panel = IslandPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true     // solo coge el teclado al pulsar el campo de texto
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true         // en reposo, los clics la atraviesan
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.delegate = self

        hub.openSettings = { [weak self] in self?.showSettings() }
        state.requestKey = { [weak self] in
            self?.panel.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let panel = self?.panel else { return }
                Env.log("teclado: ventana clave=\(panel.isKeyWindow) foco=\(panel.firstResponder.map { String(describing: type(of: $0)) } ?? "nada")")
            }
        }
        settingsWindow.keys = hub.mediaKeys
        let hosting = NSHostingView(rootView: IslandView(hub: hub))
        hosting.sizingOptions = []
        panel.contentView = hosting

        reposition()
        panel.orderFrontRegardless()

        startMonitors()
        LoginItem.shared.enableOnFirstRun()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reposition() }
        }

        // El ratón se sigue con monitores (respuesta inmediata) y un temporizador
        // lento de respaldo, por si algún movimiento no llega como evento.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.mouseMoved() }
            return event
        }) { monitors.append(local) }
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == 53, let self, self.panel.isKeyWindow else { return event }
            self.state.draft = ""
            self.collapse()
            return nil
        }) { monitors.append(keys) }

        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.heartbeat() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t

        if forcedOpen { expand() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.prewarm() }
        Env.log("geometria: \(state.geometry) marco: \(panel.frame)")
        runScript()
    }

    /// La primera vez que se abre la isla, SwiftUI tiene que montar todas las
    /// piezas (tipos de letra, símbolos, iconos) y se nota un tirón. Se monta una
    /// vez en segundo plano al arrancar, sin enseñarla, para pagar eso por adelantado.
    private func prewarm() {
        guard !state.expanded else { return }
        Perf.mark("precalentar")
        let view = ExpandedView(hub: hub, layout: hub.layout())
            .frame(width: IslandGeometry.expandedWidth)
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: IslandGeometry.expandedWidth, height: 400)
        host.layoutSubtreeIfNeeded()
        _ = host.fittingSize
        for item in hub.shelf.items { _ = FileIcons.icon(for: item.url) }
        Perf.since("precalentar", "precalentado")
    }

    // MARK: Monitores y avisos

    private func startMonitors() {
        hub.music.start()
        hub.clipboard.start()
        hub.power.start()
        hub.hud.start()
        hub.disks.start()
        hub.network.start()
        hub.lock.start()
        syncOptionalMonitors()
        hub.mediaKeys.onBrightness = { [weak self] in self?.hub.hud.pollBrightness() }
        hub.mediaKeys.sync()

        // Los que piden permiso a macOS solo arrancan si su función está activada.
        hub.settings.$v.sink { [weak self] _ in
            DispatchQueue.main.async { self?.syncOptionalMonitors() }
        }.store(in: &subscriptions)

        // Canción nueva: aviso con la carátula (que puede llegar un instante después).
        hub.music.$trackChange.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.announceTrack() }
        }.store(in: &subscriptions)
        hub.music.$artwork.sink { [weak self] _ in
            DispatchQueue.main.async {
                guard let music = self?.hub.music else { return }
                NoticeCenter.shared.update(kind: "musica") { $0.image = music.artwork; $0.tint = music.tint }
            }
        }.store(in: &subscriptions)

        // Hay aviso: la isla baja a enseñarlo. Se va: se recoge.
        hub.notices.$current.sink { [weak self] _ in
            DispatchQueue.main.async { self?.noticeChanged() }
        }.store(in: &subscriptions)
    }

    private func syncOptionalMonitors() {
        if hub.settings.isOn(.bluetooth) { hub.bluetooth.start() }
        if hub.settings.isOn(.downloads) { hub.downloads.start() }
        if hub.settings.isOn(.screenshot) { hub.screenshots.start() }
    }

    private func announceTrack() {
        let music = hub.music
        guard music.hasTrack else { return }
        NoticeCenter.shared.post(Notice(
            feature: .music, kind: "musica", symbol: "music.note", image: music.artwork, title: music.title,
            subtitle: music.artist.isEmpty ? (music.player?.displayName ?? "") : music.artist,
            short: music.title, tint: music.tint, accessory: "waveform"))
    }

    private func noticeChanged() {
        if hub.notices.current != nil {
            if state.mode == .collapsed { withAnimation(Motion.peek) { state.mode = .peek } }
        } else if state.mode == .peek {
            peekHeld = false
            panel.ignoresMouseEvents = true
            withAnimation(Motion.close) { state.mode = .collapsed }
        }
    }

    private func heartbeat() {
        tick += 1
        evaluate()
        if tick % 2 == 0 {
            hub.hud.pollBrightness()
            hub.downloads.pollProgress()
        }
        if tick % 8 == 0 { hub.mediaKeys.sync() }
        if tick % 4 == 0 {
            hub.privacy.poll()
            hub.system.poll(expanded: state.expanded)
        }
    }

    // MARK: Posición

    private func reposition() {
        guard let screen = NSScreen.islandScreen else { return }
        let geo = IslandGeometry.make(for: screen)
        state.geometry = geo
        let size = geo.panelSize
        let frame = NSRect(x: screen.frame.midX - size.width / 2,
                           y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
    }

    private func topRect(_ size: CGSize) -> NSRect {
        guard let screen = panel.screen ?? NSScreen.islandScreen else { return .zero }
        // 2 pt de más por arriba: el cursor pegado al borde también cuenta.
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height + 2)
    }

    /// Zona de la pantalla que cuenta como «encima de la isla».
    private var activeRect: NSRect {
        let geo = state.geometry
        switch state.mode {
        case .expanded: return topRect(hub.layout().size)
        case .peek:
            let size = hub.notices.current.map { hub.settings.size($0.feature) } ?? .normal
            return topRect(geo.noticeSize(size))
        case .collapsed: return topRect(geo.collapsedSize(wing: hub.restLayout().wing))
        }
    }

    /// ¿Hay archivos siendo arrastrados ahora mismo? Se sabe porque el botón está
    /// pulsado y el portapapeles de arrastre ha cambiado desde la última vez en reposo.
    private func fileDragActive() -> Bool {
        if forcedDrag { return true }
        guard NSEvent.pressedMouseButtons & 1 == 1 else {
            idleDragCount = dragPasteboard.changeCount
            return false
        }
        let pasteboard = dragPasteboard
        guard hub.settings.isOn(.shelf), pasteboard.changeCount != idleDragCount else { return false }
        // Además de archivos, cuentan las imágenes y los «archivos prometidos»
        // (así viaja la miniatura flotante de una captura recién hecha).
        let wanted: Set<String> = [
            NSPasteboard.PasteboardType.fileURL.rawValue, "public.png", "public.jpeg", "public.tiff", "com.adobe.pdf",
            "com.apple.pasteboard.promised-file-url", "com.apple.pasteboard.promised-file-content-type",
            "com.apple.NSFilePromiseItemMetaData", "Apple files promise pasteboard type", "NSPromiseContentsPboardType",
        ]
        let types = pasteboard.types?.map(\.rawValue) ?? []
        if dragLogCount != pasteboard.changeCount { dragLogCount = pasteboard.changeCount; Env.log("arrastre: \(types)") }
        return types.contains(where: wanted.contains)
    }

    // MARK: Abrir y cerrar

    /// El ratón manda cientos de eventos por segundo: basta con mirar una vez por fotograma.
    private func mouseMoved() {
        let now = CFAbsoluteTimeGetCurrent()
        guard now - lastEvaluation > 1.0 / 70 else { return }
        evaluate()
    }

    private func evaluate() {
        lastEvaluation = CFAbsoluteTimeGetCurrent()
        let dragging = fileDragActive()
        if hub.shelf.dragActive != dragging {
            withAnimation(Motion.open) { hub.shelf.dragActive = dragging }
        }
        if forcedOpen { return }
        let mouse = NSEvent.mouseLocation
        // Con archivos a rastras, la isla se despierta desde más lejos.
        let rect = dragging && !state.expanded ? topRect(state.geometry.dropZone) : activeRect
        let inside = rect.contains(mouse)

        if inside {
            collapseWork?.cancel()
            collapseWork = nil
            // Un aviso con botón o miniatura se queda quieto bajo el ratón para poder usarlo.
            if state.mode == .peek, !dragging, let notice = hub.notices.current, notice.interactive,
               hub.settings.size(notice.feature) != .small {
                if !peekHeld {
                    peekHeld = true
                    panel.ignoresMouseEvents = false
                    hub.notices.hold(true)
                }
                return
            }
            if !state.expanded && expandWork == nil {
                // Pequeña espera para no abrirse si el ratón solo pasa de largo.
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.expandWork = nil
                    let zone = self.hub.shelf.dragActive ? self.topRect(self.state.geometry.dropZone) : self.activeRect
                    if zone.contains(NSEvent.mouseLocation) { self.expand() }
                }
                expandWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + (dragging ? 0 : hub.settings.v.hoverDelay), execute: work)
            }
        } else {
            expandWork?.cancel()
            expandWork = nil
            if peekHeld {
                peekHeld = false
                panel.ignoresMouseEvents = true
                hub.notices.hold(false)
            }
            // Mientras escribes una tarea o arrastras una barra no se cierra aunque el ratón se vaya.
            let typing = panel.isKeyWindow && !state.draft.isEmpty
            if state.expanded && !typing && !state.interacting && collapseWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.collapseWork = nil
                    if !self.activeRect.contains(NSEvent.mouseLocation) && !self.state.interacting { self.collapse() }
                }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            }
        }
    }

    private func expand() {
        Perf.watch("abrir")
        peekHeld = false
        hub.notices.dismiss()
        panel.ignoresMouseEvents = false
        // La posición y el volumen se ponen al día cuando la animación ya ha
        // terminado, para que la respuesta no llegue a mitad y la interrumpa.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.state.expanded else { return }
            self.hub.music.refresh()
        }
        hub.system.poll(expanded: true)
        withAnimation(Motion.open) { state.mode = .expanded }
    }

    private func collapse() {
        Perf.watch("cerrar")
        state.interacting = false
        withAnimation(Motion.close) { state.mode = hub.notices.current == nil ? .collapsed : .peek }
        panel.ignoresMouseEvents = true
        if panel.isKeyWindow {
            // Devuelve el teclado a la app que estabas usando.
            panel.makeFirstResponder(nil)
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        // Has hecho clic en otra parte: si el ratón no está encima, se cierra.
        guard !forcedOpen, state.expanded else { return }
        if !activeRect.contains(NSEvent.mouseLocation) { collapse() }
    }

    private func showSettings(tab: Int? = nil) {
        if !forcedOpen, state.expanded { collapse() }
        settingsWindow.show(tab: tab)
    }

    // MARK: Pruebas

    /// MAGICDOCK_GUION="1:bateria enchufar 80;4:volumen 0.6" ejecuta cada orden
    /// a los segundos indicados, para simular eventos sin tener que provocarlos.
    private func runScript() {
        guard let script = Env.vars["MAGICDOCK_GUION"] else { return }
        for step in script.split(separator: ";") {
            let parts = step.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let seconds = Double(parts[0]) else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.simulate(parts[1]) }
        }
    }

    private func simulate(_ command: String) {
        let words = command.split(separator: " ").map(String.init)
        guard let verb = words.first else { return }
        let args = Array(words.dropFirst())
        Env.log("guion: \(command)")
        switch verb {
        case "bateria": hub.power.simulate(args)
        case "volumen", "brillo": hub.hud.simulate(verb, args)
        case "temporizador":
            if args.first == "cancelar" { hub.timer.cancel() } else { hub.timer.start(seconds: Double(args.first ?? "") ?? 60) }
        case "bluetooth": hub.bluetooth.simulate(args)
        case "micro", "camara", "privacidad": hub.privacy.simulate(verb, args)
        case "disco": hub.disks.simulate(args)
        case "sistema": hub.system.simulate(args)
        case "red": hub.network.simulate(args)
        case "desbloqueo": hub.lock.unlocked()
        case "idioma": hub.settings.v.language = args.first ?? "auto"
        case "tecla":
            if let key = MediaKeys.Key(rawValue: args.first ?? "") { Env.log("tecla \(key.rawValue): \(hub.mediaKeys.perform(key))") }
        case "cancion": hub.music.next()
        case "bandeja": hub.shelf.add([URL(fileURLWithPath: args.joined(separator: " "))])
        case "arrastre": forcedDrag = args.first == "on"
        case "ajustes": showSettings(tab: Int(args.first ?? ""))
        case "abrir": forcedOpen = true; expand()
        case "cerrar": forcedOpen = false; collapse()
        case "tamano":
            if args.count == 2, let f = Feature(rawValue: args[0]), let s = IslandSize(rawValue: args[1]) { hub.settings.setSize(f, s) }
        case "activar", "apagar":
            if let f = Feature(rawValue: args.first ?? "") { hub.settings.setEnabled(f, verb == "activar") }
        default: Env.log("guion: orden desconocida «\(verb)»")
        }
    }
}

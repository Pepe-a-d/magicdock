import UniformTypeIdentifiers
import AppKit
import SwiftUI
import IOBluetooth

/// Avisa cuando cambia el contenido de una carpeta (algo se crea, borra o renombra).
final class DirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?

    init?(url: URL, onChange: @escaping @MainActor () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { onChange() } }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
    }

    deinit { source?.cancel() }
}

private func visibleNames(in dir: URL) -> Set<String> {
    Set((try? FileManager.default.contentsOfDirectory(atPath: dir.path))?.filter { !$0.hasPrefix(".") } ?? [])
}

// MARK: - 2. Bandeja de archivos

struct ShelfItem: Identifiable, Equatable {
    let id = UUID()
    let url: URL
}

@MainActor
final class ShelfStore: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    /// Hay archivos siendo arrastrados por la pantalla ahora mismo.
    @Published var dragActive = false
    /// El arrastre está encima de la isla.
    @Published var targeted = false
    private let fileURL = Env.dataDir.appendingPathComponent("bandeja.json")

    init() {
        if let data = try? Data(contentsOf: fileURL), let paths = try? JSONDecoder().decode([String].self, from: data) {
            items = paths.filter { FileManager.default.fileExists(atPath: $0) }.map { ShelfItem(url: URL(fileURLWithPath: $0)) }
        }
    }

    func add(_ urls: [URL]) {
        let known = Set(items.map(\.url.path))
        let fresh = urls.filter { $0.isFileURL && !known.contains($0.path) }
        guard !fresh.isEmpty else { return }
        withAnimation(Motion.row) { items.append(contentsOf: fresh.map { ShelfItem(url: $0) }) }
        save()
    }

    /// Recibe algo soltado en la isla. Un archivo del Finder llega como ruta y se
    /// guarda solo la referencia. La miniatura flotante de una captura (o una imagen
    /// arrastrada desde otra app) aún no es un archivo: llega su contenido y se
    /// guarda una copia en la carpeta «Bandeja» de los datos de MagicDock.
    nonisolated func receive(_ provider: NSItemProvider) {
        let types = provider.registeredTypeIdentifiers
        Env.log("bandeja: soltado \(types)")
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                DispatchQueue.main.async { MainActor.assumeIsolated { self.add([url]) } }
            }
            return
        }
        guard let type = types.first(where: { UTType($0)?.conforms(to: .data) ?? false }) ?? types.first else { return }
        let suggested = provider.suggestedName
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
            // El archivo temporal solo vive dentro de este bloque: se copia ya.
            guard let url else { Env.log("bandeja: no se pudo leer (\(String(describing: error)))"); return }
            let folder = Env.dataDir.appendingPathComponent(tr("Bandeja"), isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = url.pathExtension.isEmpty ? (UTType(type)?.preferredFilenameExtension ?? "") : url.pathExtension
            var base = suggested ?? url.deletingPathExtension().lastPathComponent
            if !ext.isEmpty, base.lowercased().hasSuffix("." + ext.lowercased()) { base = String(base.dropLast(ext.count + 1)) }
            var target = folder.appendingPathComponent(base).appendingPathExtension(ext)
            var n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                target = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext); n += 1
            }
            do { try FileManager.default.copyItem(at: url, to: target) }
            catch { Env.log("bandeja: no se pudo copiar (\(error))"); return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.add([target]) } }
        }
    }

    /// Las copias propias se borran al quitarlas de la bandeja; los archivos del usuario no se tocan.
    private func discardCopies(_ urls: [URL]) {
        let folder = Env.dataDir.appendingPathComponent(tr("Bandeja")).standardizedFileURL.path + "/"
        for url in urls where url.standardizedFileURL.path.hasPrefix(folder) { try? FileManager.default.removeItem(at: url) }
    }

    func remove(_ id: UUID) {
        discardCopies(items.filter { $0.id == id }.map(\.url))
        withAnimation(Motion.row) { items.removeAll { $0.id == id } }
        save()
    }

    func clear() {
        discardCopies(items.map(\.url))
        withAnimation(Motion.row) { items.removeAll() }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items.map(\.url.path)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - 5. AirPods y Bluetooth

@MainActor
final class BluetoothMonitor: NSObject {
    private var started = false
    private var ready = false

    /// La primera vez macOS pide permiso de Bluetooth.
    func start() {
        guard !started, !Env.testing else { return }
        started = true
        IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        // Al registrarse, macOS repasa los que ya estaban conectados: esos no se anuncian.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.ready = true }
    }

    @objc private func connected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
        if ready { post(name: device.name ?? tr("Dispositivo"), audio: device.deviceClassMajor == 0x04, connected: true) }
    }

    @objc private func disconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        post(name: device.name ?? tr("Dispositivo"), audio: device.deviceClassMajor == 0x04, connected: false)
    }

    private func post(name: String, audio: Bool, connected: Bool) {
        let lower = name.lowercased()
        let symbol = lower.contains("airpods max") ? "airpodsmax"
            : lower.contains("airpods pro") ? "airpodspro"
            : lower.contains("airpods") ? "airpods"
            : audio ? "headphones" : "dot.radiowaves.left.and.right"
        NoticeCenter.shared.post(Notice(
            feature: .bluetooth, symbol: symbol, title: name,
            subtitle: connected ? tr("Conectado") : tr("Desconectado"), short: connected ? tr("Conectado") : tr("Desconectado"),
            tint: connected ? Color(red: 0.4, green: 0.7, blue: 1.0) : .white.opacity(0.7)))
    }

    /// Pruebas: «bluetooth conectar AirPods Pro de Pepe», «bluetooth desconectar …».
    func simulate(_ args: [String]) {
        let name = args.count > 1 ? args.dropFirst().joined(separator: " ") : "AirPods Pro"
        post(name: name, audio: true, connected: args.first != "desconectar")
    }
}

// MARK: - 6. Descargas en curso

@MainActor
final class DownloadsMonitor: ObservableObject {
    /// Número de descargas a medias.
    @Published private(set) var count = 0
    /// Progreso medio de 0 a 1; nil si el navegador no lo publica.
    @Published private(set) var fraction: Double?

    private static let partial: Set<String> = ["download", "crdownload", "part"]
    private var dir: URL?
    private var watcher: DirectoryWatcher?
    private var names: Set<String> = []
    private var stale: Set<String> = []
    private var progress: [String: Progress] = [:]
    private var subscribers: [String: Any] = [:]

    /// La carpeta se puede cambiar en pruebas con MAGICDOCK_DESCARGAS.
    /// La primera vez macOS pide permiso para la carpeta Descargas.
    func start() {
        guard watcher == nil else { return }
        let url: URL
        if let custom = Env.vars["MAGICDOCK_DESCARGAS"] { url = URL(fileURLWithPath: custom) }
        else if Env.testing { return }
        else { url = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
        dir = url
        names = visibleNames(in: url)
        // Restos de descargas viejas que se quedaron a medias: no cuentan como descarga en curso.
        stale = names.filter { name in
            guard isPartial(name),
                  let date = try? url.appendingPathComponent(name).resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return false }
            return date.timeIntervalSinceNow < -600
        }
        watcher = DirectoryWatcher(url: url) { [weak self] in self?.scan() }
        track(names)
        Env.log("descargas: vigilando \(url.path) (\(watcher == nil ? "sin acceso" : "ok"))")
    }

    private func isPartial(_ name: String) -> Bool {
        Self.partial.contains((name as NSString).pathExtension.lowercased())
    }

    private func scan() {
        guard let dir else { return }
        let now = visibleNames(in: dir)
        let gone = names.subtracting(now).filter(isPartial)
        let fresh = now.subtracting(names)
        names = now
        track(now)
        // Una descarga a medias desaparece y aparece un archivo nuevo: ha terminado.
        // Si desaparece sin dejar nada, se canceló.
        guard !gone.isEmpty, let done = fresh.first(where: { !isPartial($0) }) else { return }
        let url = dir.appendingPathComponent(done)
        NoticeCenter.shared.post(Notice(
            feature: .downloads, symbol: "arrow.down.circle.fill", image: FileIcons.icon(for: url),
            title: tr("Descarga terminada"), subtitle: done, short: tr("Descargado"), tint: Settings.shared.accent,
            actionLabel: tr("Abrir"), action: { NSWorkspace.shared.open(url) }))
    }

    private func track(_ all: Set<String>) {
        guard let dir else { return }
        let partial = all.filter { isPartial($0) && !stale.contains($0) }
        for name in partial where subscribers[name] == nil {
            // Safari y Chrome publican el progreso de sus descargas para quien quiera oírlo.
            let url = dir.appendingPathComponent(name)
            subscribers[name] = Progress.addSubscriber(forFileURL: url) { [weak self] p in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.progress[name] = p } }
                return nil
            }
        }
        for name in Array(subscribers.keys) where !partial.contains(name) {
            if let s = subscribers.removeValue(forKey: name) { Progress.removeSubscriber(s) }
            progress[name] = nil
        }
        if count != partial.count { count = partial.count }
        pollProgress()
    }

    func pollProgress() {
        guard count > 0 else { if fraction != nil { fraction = nil }; return }
        let known = progress.values.filter { !$0.isIndeterminate }.map(\.fractionCompleted)
        let value = known.isEmpty ? nil : known.reduce(0, +) / Double(known.count)
        if value != fraction { fraction = value }
    }
}

// MARK: - 10. Captura de pantalla reciente

@MainActor
final class ScreenshotMonitor {
    private var dir: URL?
    private var watcher: DirectoryWatcher?
    private var names: Set<String> = []

    /// La carpeta se puede cambiar en pruebas con MAGICDOCK_CAPTURAS.
    /// La primera vez macOS pide permiso para la carpeta donde guardas las capturas.
    func start() {
        guard watcher == nil else { return }
        let url: URL
        if let custom = Env.vars["MAGICDOCK_CAPTURAS"] { url = URL(fileURLWithPath: custom) }
        else if Env.testing { return }
        else if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            url = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        } else { url = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0] }
        dir = url
        names = visibleNames(in: url)
        watcher = DirectoryWatcher(url: url) { [weak self] in self?.scan() }
        Env.log("capturas: vigilando \(url.path) (\(watcher == nil ? "sin acceso" : "ok"))")
    }

    private func scan() {
        guard let dir else { return }
        let now = visibleNames(in: dir)
        let fresh = now.subtracting(names)
        names = now
        for name in fresh {
            let url = dir.appendingPathComponent(name)
            guard ["png", "jpg", "jpeg", "heic", "tiff"].contains(url.pathExtension.lowercased()), Self.isScreenshot(url) else { continue }
            // Un momento para que el archivo termine de escribirse.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.announce(url) }
        }
    }

    /// macOS marca sus capturas con un atributo; de respaldo, el nombre habitual.
    private static func isScreenshot(_ url: URL) -> Bool {
        if getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 { return true }
        let name = url.lastPathComponent.lowercased()
        return name.hasPrefix("captura de pantalla") || name.hasPrefix("screenshot") || name.hasPrefix("captura ")
    }

    private func announce(_ url: URL) {
        // La miniatura se prepara pequeña y fuera del hilo principal; una captura
        // entera son varios megapíxeles y la isla la enseña a 52 pt.
        DispatchQueue.global(qos: .userInitiated).async {
            guard let thumb = Thumb.image(url: url, max: 160) else { return }
            DispatchQueue.main.async {
                NoticeCenter.shared.post(Notice(
                    feature: .screenshot, symbol: "camera.viewfinder", image: thumb, title: tr("Captura de pantalla"),
                    subtitle: tr("Arrastra la miniatura o cópiala"), short: tr("Captura"), tint: .white,
                    actionLabel: tr("Copiar"), action: {
                        // Al copiar sí se lee la imagen entera.
                        guard let full = NSImage(contentsOf: url) else { return }
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.writeObjects([full])
                    }, dragURL: url))
            }
        }
    }
}

import AppKit
import SwiftUI

/// Lo que suena en Música o en Spotify.
///
/// El título y el estado llegan por los avisos que esas apps emiten al cambiar
/// (no hace falta permiso). Los detalles (carátula, duración, posición, volumen)
/// y los botones van por AppleScript, y ahí macOS pide permiso de Automatización
/// la primera vez. Sin ese permiso la isla sigue enseñando título y artista y
/// esconde lo que no puede saber.
@MainActor
final class MusicMonitor: ObservableObject {
    enum Player: String, CaseIterable {
        case music = "Music"
        case spotify = "Spotify"

        var bundleID: String {
            switch self {
            case .music: return "com.apple.Music"
            case .spotify: return "com.spotify.client"
            }
        }
        var notification: Notification.Name {
            switch self {
            case .music: return .init("com.apple.Music.playerInfo")
            case .spotify: return .init("com.spotify.client.PlaybackStateChanged")
            }
        }
        var displayName: String { self == .music ? tr("Música") : "Spotify" }
        var isRunning: Bool {
            !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        }
    }


    @Published private(set) var player: Player?
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var isPlaying = false
    /// Duración en segundos; 0 si no se sabe (entonces no hay barra de progreso).
    @Published private(set) var duration: Double = 0
    /// Volumen del reproductor de 0 a 1; nil si no se sabe (entonces no hay control).
    @Published private(set) var volume: Double?
    @Published private(set) var artwork: NSImage?
    @Published private var artworkTint: Color?
    /// Color de la carátula, o el acento si no hay carátula o el tinte está apagado en Ajustes.
    var tint: Color {
        Settings.shared.v.tintFromArtwork ? (artworkTint ?? Settings.shared.accent) : Settings.shared.accent
    }
    /// Sube cada vez que empieza una canción distinta: dispara el aviso breve.
    @Published private(set) var trackChange = 0
    @Published private var basePosition: Double = 0
    @Published private var baseDate = Date()

    var hasTrack: Bool { player != nil && !title.isEmpty }
    var trackKey: String { title + "\u{1F}" + artist }

    /// Posición de reproducción en segundos, calculada sin preguntar al reproductor.
    func position(at date: Date = Date()) -> Double {
        let p = isPlaying ? basePosition + date.timeIntervalSince(baseDate) : basePosition
        return duration > 0 ? min(max(p, 0), duration) : max(p, 0)
    }

    /// Los mandos y el estado van por una cola; la carátula (que tarda) por otra,
    /// para que un botón nunca tenga que esperar a que termine de llegar una imagen.
    private let scripts = ScriptRunner(label: "magicdock.applescript")
    private let artScripts = ScriptRunner(label: "magicdock.applescript.caratula")
    private var cacheKey: String { ArtworkCache.key(title: title, artist: artist) }
    private var announce = false            // no avisar de la canción que ya sonaba al abrir
    private var artworkKey = ""
    private var volumeWork: DispatchWorkItem?
    private var refreshWork: DispatchWorkItem?
    private var demo: Demo?
    private var disabled = false

    // MARK: Arranque

    func start() {
        let env = ProcessInfo.processInfo.environment
        if env["MAGICDOCK_SIN_MUSICA"] != nil { disabled = true; return }
        if env["MAGICDOCK_MUSICA_DEMO"] != nil {
            demo = Demo()
            applyDemo(playing: true)
            announce = true
            if let s = env["MAGICDOCK_DEMO_CAMBIO"], let seconds = Double(s) {
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.next() }
            }
            return
        }

        let center = DistributedNotificationCenter.default()
        for p in Player.allCases {
            center.addObserver(forName: p.notification, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo ?? [:]
                let state = (info["Player State"] as? String ?? "").lowercased()
                let name = info["Name"] as? String ?? ""
                let artist = info["Artist"] as? String ?? ""
                let album = info["Album"] as? String ?? ""
                let ms = (info["Duration"] as? NSNumber)?.doubleValue ?? (info["Total Time"] as? NSNumber)?.doubleValue
                let pos = (info["Playback Position"] as? NSNumber)?.doubleValue
                Task { @MainActor in
                    self?.handleNotification(p, state: state, title: name, artist: artist, album: album,
                                             duration: ms.map { $0 / 1000 }, position: pos)
                }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            Task { @MainActor in
                guard let self, let current = self.player, current.bundleID == id else { return }
                self.clear()
            }
        }
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.announce = true }
    }

    // MARK: Estado

    private func handleNotification(_ p: Player, state: String, title: String, artist: String, album: String,
                                    duration: Double?, position: Double?) {
        guard state == "playing" || player == p || player == nil else { return }
        if state == "stopped" && title.isEmpty {
            if player == p { clear() }
            return
        }
        update(player: p, playing: state == "playing", title: title, artist: artist, album: album,
               duration: duration, position: position, volume: nil)
        refresh(p)
    }

    private func update(player p: Player, playing: Bool, title newTitle: String, artist newArtist: String,
                        album newAlbum: String, duration newDuration: Double?, position: Double?, volume newVolume: Double?) {
        let now = Date()
        let frozen = self.position(at: now)
        let oldKey = trackKey
        player = p
        if !newTitle.isEmpty {
            title = newTitle
            artist = newArtist
            album = newAlbum
        }
        let changed = trackKey != oldKey
        if changed { duration = 0 }
        if let d = newDuration, d > 0 { duration = d }
        if let v = newVolume { volume = v }
        isPlaying = playing
        basePosition = position ?? (changed ? 0 : frozen)
        baseDate = now
        if changed {
            if artworkKey != trackKey {
                // Si esta canción ya se vio antes, su carátula sale al instante.
                if let known = ArtworkCache.shared.cached(cacheKey) {
                    artworkKey = trackKey
                    setArtwork(known)
                    Env.log("rendimiento: carátula al instante (guardada)")
                } else {
                    setArtwork(nil)
                }
            }
            if playing && announce { trackChange += 1 }
        }
    }

    private func clear() {
        player = nil
        title = ""
        artist = ""
        album = ""
        isPlaying = false
        duration = 0
        volume = nil
        basePosition = 0
        artworkKey = ""
        setArtwork(nil)
    }

    private func setArtwork(_ image: NSImage?) {
        artwork = image
        artworkTint = image.flatMap(Self.tint(of:))
    }

    // MARK: Preguntar al reproductor

    /// Pide los detalles a los reproductores que ya estén abiertos (nunca abre uno).
    func refresh() {
        guard demo == nil, !disabled else { return }
        if let p = player, p.isRunning {
            refresh(p)
        } else {
            for p in Player.allCases where p.isRunning { refresh(p) }
        }
    }

    private func refresh(_ p: Player) {
        let durationLine = p == .spotify ? "set d to (duration of t) / 1000" : "set d to duration of t"
        let artLine = p == .spotify ? "set u to artwork url of t" : "set u to \"\""
        let source = """
        tell application "\(p.rawValue)"
            if player state is stopped then return "stopped"
            set s to "paused"
            if player state is playing then set s to "playing"
            set t to current track
            set d to 0
            try
                \(durationLine)
            end try
            set u to ""
            try
                \(artLine)
            end try
            set al to ""
            try
                set al to album of t
            end try
            return s & linefeed & (name of t) & linefeed & (artist of t) & linefeed & al & linefeed & d & linefeed & (player position) & linefeed & (sound volume) & linefeed & u
        end tell
        """
        run(source) { [weak self] text, _ in
            guard let self, let text else { return }
            let parts = text.components(separatedBy: "\n")
            guard parts.count >= 8 else {
                if parts.first == "stopped", self.player == p { self.clear() }
                return
            }
            let playing = parts[0] == "playing"
            guard playing || self.player == p || self.player == nil else { return }
            self.update(player: p, playing: playing, title: parts[1], artist: parts[2], album: parts[3],
                        duration: Self.number(parts[4]), position: Self.number(parts[5]),
                        volume: Self.number(parts[6]).map { min(max($0 / 100, 0), 1) })
            self.loadArtwork(p, url: parts[7])
        }
    }

    /// AppleScript escribe los decimales con coma en un Mac en español.
    private static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
    }

    private func loadArtwork(_ p: Player, url: String) {
        let key = trackKey
        guard artworkKey != key else { return }
        artworkKey = key
        Perf.mark("caratula")
        let store = cacheKey
        let finish: @Sendable (Data?) -> Void = { [weak self] data in
            // Reducir y descodificar fuera del hilo principal; a la isla llega ya lista.
            DispatchQueue.global(qos: .userInitiated).async {
                let image = data.flatMap { ArtworkCache.shared.store(store, data: $0) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self, self.trackKey == key else { return }
                        self.setArtwork(image)
                        Perf.since("caratula", "carátula lista (\(data?.count ?? 0) bytes → \(Int(image?.representations.first?.pixelsWide ?? 0)) px)")
                    }
                }
            }
        }
        switch p {
        case .spotify:
            // La dirección la da el propio Spotify y apunta a su servidor de carátulas.
            guard let link = URL(string: url), link.scheme == "https" else { finish(nil); return }
            URLSession.shared.dataTask(with: link) { data, _, _ in finish(data) }.resume()
        case .music:
            let title = self.title, artist = self.artist, album = self.album
            artScripts.run("tell application \"Music\" to get raw data of artwork 1 of current track") { _, data in
                if let data, NSImage(data: data) != nil {
                    finish(data)
                } else {
                    // Las canciones en streaming que no están en la biblioteca no traen
                    // carátula: se busca en el catálogo de Apple por título y artista.
                    Self.storeArtwork(title: title, artist: artist, album: album) { data in finish(data) }
                }
            }
        }
    }

    /// Busca la carátula en el catálogo público de iTunes/Apple Music.
    /// Solo devuelve algo si coincide el título o el artista, para no poner la de otra canción.
    private nonisolated static func storeArtwork(title: String, artist: String, album: String,
                                                 completion: @escaping @Sendable (Data?) -> Void) {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: "\(artist) \(title)"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "10"),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "US"),
        ]
        guard !title.isEmpty, let url = components.url else { completion(nil); return }
        func norm(_ text: String) -> String {
            text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        URLSession.shared.dataTask(with: url) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else { completion(nil); return }
            var best: (score: Int, art: String)?
            for r in results {
                guard let art = r["artworkUrl100"] as? String else { continue }
                let name = norm(r["trackName"] as? String ?? "")
                let who = norm(r["artistName"] as? String ?? "")
                let disc = norm(r["collectionName"] as? String ?? "")
                var score = 0
                if name == norm(title) { score += 3 } else if name.contains(norm(title)) || norm(title).contains(name) { score += 1 }
                if !artist.isEmpty, who.contains(norm(artist)) || norm(artist).contains(who) { score += 2 }
                if !album.isEmpty, disc.hasPrefix(norm(album)) { score += 1 }
                if score > (best?.score ?? 0) { best = (score, art) }
            }
            guard let best, best.score >= 3,
                  let big = URL(string: best.art.replacingOccurrences(of: "100x100bb", with: "600x600bb")) else {
                completion(nil); return
            }
            URLSession.shared.dataTask(with: big) { image, _, _ in completion(image) }.resume()
        }.resume()
    }

    // MARK: Mandos

    func playPause() {
        if demo != nil { applyDemo(playing: !isPlaying, keepPosition: true); return }
        guard let p = target else { return }
        // Respuesta inmediata en pantalla; el reproductor lo confirma después.
        let frozen = position()
        isPlaying.toggle()
        basePosition = frozen
        baseDate = Date()
        command(p, "playpause")
    }

    func next() {
        if demo != nil { demo?.step(1); applyDemo(playing: true); return }
        guard let p = target else { return }
        command(p, "next track")
    }

    func previous() {
        if demo != nil {
            if position() > 3 { applyDemo(playing: isPlaying) } else { demo?.step(-1); applyDemo(playing: true) }
            return
        }
        guard let p = target else { return }
        command(p, "previous track")
    }

    func seek(to seconds: Double) {
        let clamped = duration > 0 ? min(max(seconds, 0), duration) : max(seconds, 0)
        basePosition = clamped
        baseDate = Date()
        guard demo == nil, let p = target else { return }
        command(p, "set player position to " + String(format: "%.1f", clamped), thenRefresh: false)
    }

    func setVolume(_ value: Double) {
        let clamped = min(max(value, 0), 1)
        volume = clamped
        guard demo == nil, let p = target else { return }
        // Al arrastrar llegan muchos valores seguidos: solo se envía el último.
        volumeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.command(p, "set sound volume to \(Int((clamped * 100).rounded()))", thenRefresh: false)
        }
        volumeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06, execute: work)
    }

    private var target: Player? {
        if let p = player, p.isRunning { return p }
        return Player.allCases.first(where: \.isRunning)
    }

    private func command(_ p: Player, _ verb: String, thenRefresh: Bool = true) {
        run("tell application \"\(p.rawValue)\" to \(verb)") { _, _ in }
        guard thenRefresh else { return }
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh(p) }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    private func run(_ source: String, completion: @escaping @MainActor (String?, Data?) -> Void) {
        scripts.run(source, completion: completion)
    }

    // MARK: Color de la carátula

    /// Color medio de la carátula, avivado para que sirva de acento sobre negro.
    private static func tint(of image: NSImage) -> Color? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .medium
        image.draw(in: NSRect(x: 0, y: 0, width: 1, height: 1), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let color = rep.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB) else { return nil }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.12 { return Color(white: 0.85) }   // carátulas grises: acento claro neutro
        return Color(hue: h, saturation: min(max(s * 1.5, 0.5), 0.85), brightness: min(max(b * 1.4, 0.8), 0.98))
    }

    // MARK: Modo de prueba

    /// Tres canciones inventadas para probar la isla sin reproductor.
    private struct Demo {
        var index = 0
        let tracks: [(String, String, String, Double, NSColor, NSColor)] = [
            ("Luz de neón", "Los Satélites", "Órbita baja", 215, .systemPink, .systemIndigo),
            ("Carretera al sur", "Marea Alta", "Kilómetro cero", 187, .systemTeal, .systemGreen),
            ("Medianoche en Shibuya", "Hanami Club", "Sakura", 242, .systemOrange, .systemRed),
        ]
        mutating func step(_ by: Int) { index = (index + by + tracks.count) % tracks.count }

        var artwork: NSImage {
            let t = tracks[index]
            return NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
                NSGradient(starting: t.4, ending: t.5)?.draw(in: rect, angle: 60)
                NSColor.white.withAlphaComponent(0.25).setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: 80, dy: 80).offsetBy(dx: 40, dy: -30)).fill()
                return true
            }
        }
    }

    private func applyDemo(playing: Bool, keepPosition: Bool = false) {
        guard let demo else { return }
        let t = demo.tracks[demo.index]
        let pos = keepPosition ? position() : 0
        update(player: .music, playing: playing, title: t.0, artist: t.1, album: t.2,
               duration: t.3, position: keepPosition ? pos : (title.isEmpty ? 47 : 0), volume: volume ?? 0.6)
        if artworkKey != trackKey {
            artworkKey = trackKey
            setArtwork(demo.artwork)
        }
    }
}

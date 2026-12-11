import AppKit
import ImageIO

/// Imágenes pequeñas y ya descodificadas. Una carátula puede venir a 800 px o más
/// y la isla la enseña a 72 pt: reducirla una vez (fuera del hilo principal) evita
/// que cada fotograma de una animación tenga que reescalarla.
enum Thumb {
    private static func make(_ source: CGImageSource?, max: Int) -> CGImage? {
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,     // descodifica ahora, no al pintar
            kCGImageSourceThumbnailMaxPixelSize: max,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func image(data: Data, max: Int) -> NSImage? {
        make(CGImageSourceCreateWithData(data as CFData, nil), max: max).map { NSImage(cgImage: $0, size: .zero) }
    }

    static func image(url: URL, max: Int) -> NSImage? {
        make(CGImageSourceCreateWithURL(url as CFURL, nil), max: max).map { NSImage(cgImage: $0, size: .zero) }
    }
}

/// Carátulas ya vistas: en memoria mientras la app está abierta y en disco (JPEG
/// pequeños) para que la próxima vez salgan al instante. El disco tiene un tope y
/// se limpia solo, borrando primero las que llevan más tiempo sin usarse.
final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()
    static let limitBytes = 50 * 1024 * 1024
    private static let side = 300

    private let memory = NSCache<NSString, NSImage>()
    private let folder: URL
    private let io = DispatchQueue(label: "magicdock.caratulas", qos: .utility)

    private init() {
        memory.countLimit = 60
        if Env.testing {
            folder = Env.dataDir.appendingPathComponent("Caratulas", isDirectory: true)
        } else {
            let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            folder = caches.appendingPathComponent("com.pepe.magicdock/Caratulas", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        io.asyncAfter(deadline: .now() + 5) { [self] in prune() }
    }

    /// Nombre de archivo estable a partir del título y el artista.
    static func key(title: String, artist: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (title.lowercased() + "\u{1F}" + artist.lowercased()).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    private func file(_ key: String) -> URL { folder.appendingPathComponent(key + ".jpg") }

    /// Lectura inmediata: memoria y, si no, disco (un JPEG de unos 25 KB).
    func cached(_ key: String) -> NSImage? {
        if let image = memory.object(forKey: key as NSString) { return image }
        let url = file(key)
        guard let image = Thumb.image(url: url, max: Self.side) else { return nil }
        memory.setObject(image, forKey: key as NSString)
        // La fecha de modificación hace de «último uso» para la limpieza.
        io.async { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path) }
        return image
    }

    /// Reduce la carátula recién llegada, la recuerda y la guarda. Llamar fuera del hilo principal.
    func store(_ key: String, data: Data) -> NSImage? {
        guard let image = Thumb.image(data: data, max: Self.side) else { return nil }
        memory.setObject(image, forKey: key as NSString)
        io.async { [self] in
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let jpeg = NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.82])
            else { return }
            try? jpeg.write(to: file(key), options: .atomic)
            stored += 1
            if stored % 40 == 0 { prune() }
        }
        return image
    }

    private var stored = 0

    /// Si la carpeta pasa del tope, borra las menos usadas hasta dejarla al 80 %.
    private func prune() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }
        var files = urls.compactMap { url -> (URL, Int, Date)? in
            guard let v = try? url.resourceValues(forKeys: Set(keys)), let size = v.fileSize else { return nil }
            return (url, size, v.contentModificationDate ?? .distantPast)
        }
        var total = files.reduce(0) { $0 + $1.1 }
        Env.log("carátulas: \(files.count) guardadas, \(total / 1024) KB")
        guard total > Self.limitBytes else { return }
        files.sort { $0.2 < $1.2 }
        for (url, size, _) in files where total > Self.limitBytes * 8 / 10 {
            try? FileManager.default.removeItem(at: url)
            total -= size
        }
    }
}

/// Iconos de archivo para la bandeja: pedirlos al sistema en cada repintado es lento.
@MainActor
enum FileIcons {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(for url: URL) -> NSImage {
        if let icon = cache.object(forKey: url.path as NSString) { return icon }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)
        cache.setObject(icon, forKey: url.path as NSString)
        return icon
    }
}

/// Ejecuta AppleScript en su propia cola y guarda los guiones ya compilados,
/// para no compilar el mismo texto cada vez que se pulsa un botón.
final class ScriptRunner: @unchecked Sendable {
    private let queue: DispatchQueue
    private var compiled: [String: NSAppleScript] = [:]

    init(label: String) { queue = DispatchQueue(label: label, qos: .userInitiated) }

    func run(_ source: String, completion: @escaping @MainActor (String?, Data?) -> Void) {
        queue.async { [self] in
            if compiled.count > 24 { compiled.removeAll() }
            let script = compiled[source] ?? NSAppleScript(source: source)
            compiled[source] = script
            var error: NSDictionary?
            let result = script?.executeAndReturnError(&error)
            let text = error == nil ? result?.stringValue : nil
            let data = error == nil ? result?.data : nil
            Task { @MainActor in completion(text, data) }
        }
    }
}

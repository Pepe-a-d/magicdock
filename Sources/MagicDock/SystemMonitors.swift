import AppKit
import SwiftUI
import IOKit.ps
import CoreAudio
import CoreMediaIO
import Network

private let good = Color(red: 0.35, green: 0.85, blue: 0.45)
private let warn = Color(red: 1.0, green: 0.45, blue: 0.3)

// MARK: - 1. Batería y carga

@MainActor
final class PowerMonitor: ObservableObject {
    @Published private(set) var hasBattery = false
    @Published private(set) var percent = 100
    @Published private(set) var onAC = true
    private var started = false

    /// Rayo en reposo: enchufado y todavía cargando.
    var showsBolt: Bool { hasBattery && onAC && percent < 100 }

    func start() {
        read(announce: false)
        started = true
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { MainActor.assumeIsolated { monitor.read(announce: true) } }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func read(announce: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let current = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            let ac = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            apply(hasBattery: true, percent: max > 0 ? current * 100 / max : current, onAC: ac, announce: announce)
            return
        }
        apply(hasBattery: false, percent: 100, onAC: true, announce: false)
    }

    private func apply(hasBattery: Bool, percent newPercent: Int, onAC ac: Bool, announce: Bool) {
        let wasAC = onAC, old = percent
        self.hasBattery = hasBattery
        percent = newPercent
        onAC = ac
        Env.log("bateria: \(newPercent) % ac=\(ac)")
        guard announce, hasBattery else { return }
        let low = Settings.shared.v.lowBattery
        if ac != wasAC {
            NoticeCenter.shared.post(Notice(
                feature: .battery, symbol: ac ? "battery.100percent.bolt" : Self.symbol(newPercent),
                title: ac ? tr("Cargando") : tr("Con batería"), subtitle: tr("%d %% de batería", newPercent),
                short: "\(newPercent) %", tint: ac ? good : .white))
        } else if !ac, (old > low && newPercent <= low) || (old > 10 && newPercent <= 10) {
            NoticeCenter.shared.post(Notice(
                feature: .battery, symbol: "battery.25percent", title: tr("Batería baja"),
                subtitle: tr("Queda un %d %%. Enchufa el cargador.", newPercent), short: "\(newPercent) %", tint: warn))
        }
    }

    static func symbol(_ percent: Int) -> String {
        switch percent {
        case 88...: return "battery.100percent"
        case 63...: return "battery.75percent"
        case 38...: return "battery.50percent"
        case 13...: return "battery.25percent"
        default: return "battery.0percent"
        }
    }

    /// Pruebas: «enchufar 80», «desenchufar 55», «nivel 18».
    func simulate(_ args: [String]) {
        let value = args.count > 1 ? Int(args[1]) ?? percent : percent
        switch args.first {
        case "enchufar": apply(hasBattery: true, percent: value, onAC: true, announce: true)
        case "desenchufar": apply(hasBattery: true, percent: value, onAC: false, announce: true)
        default: apply(hasBattery: true, percent: value, onAC: onAC, announce: true)
        }
    }
}

// MARK: - 3. Volumen y brillo

@MainActor
final class HUDMonitor {
    private var lastVolume: Float = -1
    private var lastMuted = false
    private var lastBrightness: Float = -1
    private var brightnessDead = false
    private var boundDevice: AudioDeviceID = 0
    private var ready = false

    private typealias BrightnessFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    /// macOS no ofrece una forma pública de leer el brillo: se usa una función interna.
    private let brightnessFn: BrightnessFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        return unsafeBitCast(symbol, to: BrightnessFn.self)
    }()

    private static let virtualVolume = AudioObjectPropertySelector(0x766D_7663) // 'vmvc'

    private func address(_ selector: AudioObjectPropertySelector,
                         _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                         _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    func start() {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.bind(); self?.volumeChanged() }
        }
        bind()
        if let v = readVolume() { lastVolume = v.level; lastMuted = v.muted }
        if let b = readBrightness() { lastBrightness = b }
        Env.log("volumen inicial: \(lastVolume) brillo inicial: \(lastBrightness)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.ready = true }
    }

    private var outputDevice: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    private func bind() {
        let device = outputDevice
        guard device != 0, device != boundDevice else { return }
        boundDevice = device
        let out = kAudioDevicePropertyScopeOutput
        for var a in [address(Self.virtualVolume, out), address(kAudioDevicePropertyVolumeScalar, out),
                      address(kAudioDevicePropertyVolumeScalar, out, 1), address(kAudioDevicePropertyMute, out)] {
            guard AudioObjectHasProperty(device, &a) else { continue }
            AudioObjectAddPropertyListenerBlock(device, &a, DispatchQueue.main) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.volumeChanged() }
            }
        }
    }

    private func readVolume() -> (level: Float, muted: Bool)? {
        let device = outputDevice
        guard device != 0 else { return nil }
        let out = kAudioDevicePropertyScopeOutput
        var level: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var found = false
        for var a in [address(Self.virtualVolume, out), address(kAudioDevicePropertyVolumeScalar, out),
                      address(kAudioDevicePropertyVolumeScalar, out, 1)] {
            if AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &level) == noErr {
                found = true
                break
            }
        }
        guard found else { return nil }
        var muted: UInt32 = 0
        var muteSize = UInt32(MemoryLayout<UInt32>.size)
        var m = address(kAudioDevicePropertyMute, out)
        if AudioObjectHasProperty(device, &m) { AudioObjectGetPropertyData(device, &m, 0, nil, &muteSize, &muted) }
        return (level, muted != 0)
    }

    private func volumeChanged() {
        guard let v = readVolume() else { return }
        guard abs(v.level - lastVolume) > 0.004 || v.muted != lastMuted else { return }
        lastVolume = v.level
        lastMuted = v.muted
        if ready { postVolume(Double(v.level), muted: v.muted) }
    }

    private func postVolume(_ level: Double, muted: Bool) {
        let silent = muted || level < 0.005
        let symbol = silent ? "speaker.slash.fill" : level < 0.34 ? "speaker.wave.1.fill" : level < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        NoticeCenter.shared.post(Notice(
            feature: .volume, kind: "volumen", symbol: symbol, title: silent ? tr("Silencio") : tr("Volumen"),
            short: "\(Int((level * 100).rounded())) %", tint: .white, progress: silent ? 0 : level))
    }

    private func readBrightness() -> Float? {
        guard !brightnessDead, let fn = brightnessFn else { return nil }
        var value: Float = 0
        guard fn(CGMainDisplayID(), &value) == 0 else { brightnessDead = true; return nil }
        return value
    }

    /// El brillo no avisa de sus cambios: se mira cada medio segundo. Los ajustes
    /// automáticos por luz ambiente van en pasos muy pequeños y no cuentan.
    func pollBrightness() {
        guard Settings.shared.isOn(.volume), let b = readBrightness() else { return }
        let delta = abs(b - lastBrightness)
        let showing = NoticeCenter.shared.current?.kind == "brillo"
        if lastBrightness >= 0, ready, delta > (showing ? 0.004 : 0.03) { postBrightness(Double(b)) }
        lastBrightness = b
    }

    private func postBrightness(_ level: Double) {
        NoticeCenter.shared.post(Notice(
            feature: .volume, kind: "brillo", symbol: level < 0.4 ? "sun.min.fill" : "sun.max.fill", title: tr("Brillo"),
            short: "\(Int((level * 100).rounded())) %", tint: Color(red: 1, green: 0.85, blue: 0.4), progress: level))
    }

    /// Pruebas: «volumen 0.6», «brillo 0.4».
    func simulate(_ what: String, _ args: [String]) {
        let level = Double(args.first ?? "") ?? 0.5
        if what == "brillo" { postBrightness(level) } else { postVolume(level, muted: false) }
    }
}

// MARK: - 4. Temporizador

@MainActor
final class TimerStore: ObservableObject {
    @Published private(set) var end: Date?
    @Published private(set) var total: Double = 0
    @Published private(set) var pausedRemaining: Double?
    private var work: DispatchWorkItem?

    var active: Bool { end != nil || pausedRemaining != nil }
    var paused: Bool { pausedRemaining != nil }

    func remaining(at date: Date = Date()) -> Double {
        if let p = pausedRemaining { return p }
        return max(0, end?.timeIntervalSince(date) ?? 0)
    }

    func start(seconds: Double) {
        total = seconds
        pausedRemaining = nil
        run(seconds)
    }

    func pause() {
        guard end != nil else { return }
        pausedRemaining = remaining()
        end = nil
        work?.cancel()
    }

    func resume() {
        guard let p = pausedRemaining else { return }
        pausedRemaining = nil
        run(p)
    }

    func cancel() {
        work?.cancel()
        end = nil
        pausedRemaining = nil
    }

    private func run(_ seconds: Double) {
        end = Date().addingTimeInterval(seconds)
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.finish() }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func finish() {
        let minutes = Int((total / 60).rounded())
        end = nil
        pausedRemaining = nil
        if Settings.shared.v.timerSound, Settings.shared.isOn(.timer) { NSSound(named: "Glass")?.play() }
        NoticeCenter.shared.post(Notice(
            feature: .timer, symbol: "timer", symbolAfter: "bell.fill", title: tr("Temporizador terminado"),
            subtitle: total < 60 ? tr("%d segundos", Int(total)) : "\(minutes) min", short: tr("¡Tiempo!"),
            tint: Settings.shared.accent))
    }
}

// MARK: - 7. Micrófono y cámara en uso

@MainActor
final class PrivacyMonitor: ObservableObject {
    @Published private(set) var micInUse = false
    @Published private(set) var cameraInUse = false
    private var forced: (mic: Bool, camera: Bool)?

    func poll() {
        guard Settings.shared.isOn(.privacy) else {
            if micInUse { micInUse = false }
            if cameraInUse { cameraInUse = false }
            return
        }
        let mic = forced?.mic ?? Self.readMic()
        let camera = forced?.camera ?? Self.readCamera()
        if mic != micInUse { micInUse = mic }
        if camera != cameraInUse { cameraInUse = camera }
    }

    private static func readMic() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running: UInt32 = 0
        var runningSize = UInt32(MemoryLayout<UInt32>.size)
        var r = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(device, &r, 0, nil, &runningSize, &running) == noErr && running != 0
    }

    private static func readCamera() -> Bool {
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                          mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                          mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(system, &a, 0, nil, &size) == 0, size > 0 else { return false }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &a, 0, nil, size, &used, &ids) == 0 else { return false }
        for id in ids {
            var r = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var running: UInt32 = 0
            if CMIOObjectGetPropertyData(id, &r, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == 0, running != 0 {
                return true
            }
        }
        return false
    }

    /// Pruebas: «micro on», «camara on», «privacidad real».
    func simulate(_ what: String, _ args: [String]) {
        let on = args.first == "on"
        if what == "privacidad" { forced = nil } else {
            forced = (what == "micro" ? on : (forced?.mic ?? false), what == "camara" ? on : (forced?.camera ?? false))
        }
        poll()
        Env.log("privacidad: micro=\(micInUse) camara=\(cameraInUse) real=(\(Self.readMic()), \(Self.readCamera()))")
    }
}

// MARK: - 8. Discos y USB

@MainActor
final class DiskMonitor: ObservableObject {
    struct Volume: Identifiable, Equatable {
        let url: URL
        let name: String
        var id: URL { url }
    }

    @Published private(set) var volumes: [Volume] = []
    private var ready = false

    func start() {
        refresh()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            let name = note.userInfo?[NSWorkspace.localizedVolumeNameUserInfoKey] as? String
            Task { @MainActor in self?.mounted(url: url, name: name) }
        }
        center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.ready = true }
    }

    private func refresh() {
        let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeLocalizedNameKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        volumes = urls.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            let external = (v.volumeIsEjectable ?? false) || (v.volumeIsRemovable ?? false) || v.volumeIsInternal == false
            guard external, url.path != "/" else { return nil }
            return Volume(url: url, name: v.volumeLocalizedName ?? url.lastPathComponent)
        }
        Env.log("discos: \(volumes.map(\.name))")
    }

    private func mounted(url: URL?, name: String?) {
        refresh()
        guard ready, let url, volumes.contains(where: { $0.url.path == url.path }) else { return }
        NoticeCenter.shared.post(Notice(
            feature: .disks, symbol: "externaldrive.fill", title: name ?? url.lastPathComponent,
            subtitle: tr("Disco conectado"), short: tr("Conectado"), tint: .white,
            actionLabel: tr("Expulsar"), action: { [weak self] in self?.eject(url) }))
    }

    func eject(_ url: URL) {
        DispatchQueue.global().async {
            let error: Error?
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: url); error = nil } catch let e { error = e }
            Task { @MainActor in
                self.refresh()
                if error != nil {
                    NoticeCenter.shared.post(Notice(feature: .disks, symbol: "exclamationmark.triangle.fill",
                                                    title: tr("No se pudo expulsar"), subtitle: tr("Algún programa lo está usando"),
                                                    short: tr("En uso"), tint: warn))
                }
            }
        }
    }

    /// Pruebas: «disco NOMBRE» enseña el aviso sin disco real.
    func simulate(_ args: [String]) {
        let name = args.isEmpty ? "USB de prueba" : args.joined(separator: " ")
        volumes.append(Volume(url: URL(fileURLWithPath: "/Volumes/" + name), name: name))
        NoticeCenter.shared.post(Notice(feature: .disks, symbol: "externaldrive.fill", title: name,
                                        subtitle: tr("Disco conectado"), short: tr("Conectado"), tint: .white,
                                        actionLabel: tr("Expulsar"), action: { [weak self] in self?.volumes.removeAll { $0.name == name } }))
    }
}

// MARK: - 9. Disco casi lleno y uso del Mac

@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var cpu: Double = 0
    @Published private(set) var memory: Double = 0
    @Published private(set) var freeGB: Double = 0
    private var lastTicks: (used: Double, total: Double)?
    private var warned = false
    private var lastDiskCheck = Date.distantPast

    var lowDisk: Bool { freeGB > 0 && freeGB < Settings.shared.v.minFreeGB }

    /// El procesador y la memoria solo se miden con la isla desplegada; el disco, cada medio minuto.
    func poll(expanded: Bool) {
        guard Settings.shared.isOn(.system) else { return }
        if expanded {
            if let t = Self.cpuTicks() {
                if let last = lastTicks, t.total > last.total {
                    cpu = min(max((t.used - last.used) / (t.total - last.total), 0), 1)
                }
                lastTicks = t
            }
            if let m = Self.memoryUsed() { memory = m }
        } else {
            lastTicks = nil
        }
        if Date().timeIntervalSince(lastDiskCheck) > 30 {
            lastDiskCheck = Date()
            setFree(Self.freeDisk())
        }
    }

    private func setFree(_ gb: Double) {
        freeGB = gb
        Env.log("sistema: libre \(String(format: "%.2f", gb)) GB cpu \(Int(cpu * 100)) % mem \(Int(memory * 100)) %")
        if lowDisk && !warned {
            warned = true
            NoticeCenter.shared.post(Notice(
                feature: .system, symbol: "internaldrive.fill", title: tr("Disco casi lleno"),
                subtitle: tr("Quedan %@ libres", Self.format(gb)), short: Self.format(gb), tint: warn))
        } else if !lowDisk {
            warned = false
        }
    }

    static func format(_ gb: Double) -> String {
        Lang.number(String(format: gb < 10 ? "%.1f GB" : "%.0f GB", gb))
    }

    private static func freeDisk() -> Double {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let bytes = (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        return Double(bytes) / 1_000_000_000
    }

    private static func cpuTicks() -> (used: Double, total: Double)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let user = Double(info.cpu_ticks.0), system = Double(info.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2), nice = Double(info.cpu_ticks.3)
        return (user + system + nice, user + system + nice + idle)
    }

    private static func memoryUsed() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let used = Double(stats.active_count + stats.wire_count + stats.compressor_page_count) * Double(pageSize)
        return min(used / Double(ProcessInfo.processInfo.physicalMemory), 1)
    }

    /// Pruebas: «sistema 2.1» finge ese espacio libre en GB.
    func simulate(_ args: [String]) {
        warned = false
        setFree(Double(args.first ?? "") ?? 2.1)
        lastDiskCheck = Date()
    }
}

// MARK: - 11. Cambio de red

@MainActor
final class NetworkMonitor {
    private let monitor = NWPathMonitor()
    private var last: String?

    func start() {
        monitor.pathUpdateHandler = { [weak self] path in
            let kind: String
            if path.status != .satisfied { kind = "sin" }
            else if path.usesInterfaceType(.wiredEthernet) { kind = "cable" }
            else if path.usesInterfaceType(.wifi) { kind = path.isExpensive ? "compartida" : "wifi" }
            else if path.usesInterfaceType(.cellular) { kind = "compartida" }
            else { kind = "otra" }
            Task { @MainActor in self?.changed(kind) }
        }
        monitor.start(queue: DispatchQueue(label: "magicdock.red"))
    }

    private func changed(_ kind: String, force: Bool = false) {
        Env.log("red: \(kind)")
        defer { last = kind }
        guard force || (last != nil && last != kind) else { return }
        let (symbol, title, short): (String, String, String)
        switch kind {
        case "sin": (symbol, title, short) = ("wifi.slash", tr("Sin conexión"), tr("Sin red"))
        case "cable": (symbol, title, short) = ("cable.connector", tr("Conectado por cable"), tr("Cable"))
        case "compartida": (symbol, title, short) = ("personalhotspot", tr("Conexión compartida"), tr("Compartida"))
        case "wifi": (symbol, title, short) = ("wifi", tr("Conectado por Wi-Fi"), "Wi-Fi")
        default: (symbol, title, short) = ("network", tr("Conectado"), tr("Conectado"))
        }
        NoticeCenter.shared.post(Notice(feature: .network, symbol: symbol, title: title,
                                        subtitle: kind == "sin" ? tr("Se ha perdido Internet") : tr("Vuelve a haber Internet"),
                                        short: short, tint: kind == "sin" ? warn : good))
    }

    /// Pruebas: «red sin», «red wifi», «red cable».
    func simulate(_ args: [String]) { changed(args.first ?? "sin", force: true) }
}

// MARK: - 12. Desbloqueo

@MainActor
final class LockMonitor {
    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.unlocked() }
        }
    }

    func unlocked() {
        // Un instante de espera para que la pantalla ya se vea cuando baja el aviso.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NoticeCenter.shared.post(Notice(feature: .lock, symbol: "lock.fill", symbolAfter: "lock.open.fill",
                                            title: tr("Desbloqueado"), short: tr("Hola"), tint: .white))
        }
    }
}

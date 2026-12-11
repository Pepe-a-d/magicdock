import AppKit
import ApplicationServices
import CoreAudio

/// Captura las teclas de volumen y brillo para que macOS no enseñe su indicador:
/// MagicDock aplica el cambio por su cuenta y enseña el aviso en la isla.
/// Necesita el permiso de Accesibilidad; sin él no captura nada y todo sigue como siempre.
@MainActor
final class MediaKeys: ObservableObject {
    enum Key: String { case volumeUp = "subir", volumeDown = "bajar", mute = "silencio", brightnessUp = "brillo+", brightnessDown = "brillo-" }

    @Published private(set) var trusted = false
    @Published private(set) var active = false
    /// Se llama tras cambiar el brillo, para que el aviso salga al momento.
    var onBrightness: () -> Void = {}

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var asked = false

    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32
    private let brightness: (get: GetFn, set: SetFn)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let g = dlsym(handle, "DisplayServicesGetBrightness"), let s = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return (unsafeBitCast(g, to: GetFn.self), unsafeBitCast(s, to: SetFn.self))
    }()

    /// Pone o quita la captura según los ajustes y el permiso. Se llama cada pocos segundos.
    func sync() {
        let wanted = Settings.shared.v.hideSystemHUD && Settings.shared.isOn(.volume)
        let ok = AXIsProcessTrusted()
        if ok != trusted { trusted = ok }
        if wanted, !ok, !asked, !Env.testing {
            asked = true
            requestPermission()
        }
        if wanted, ok {
            if tap == nil { install() }
        } else if tap != nil {
            remove()
        }
    }

    /// Enseña el diálogo de macOS que lleva a Privacidad y seguridad → Accesibilidad.
    func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func install() {
        let mask = CGEventMask(1) << 14     // eventos «definidos por el sistema»: ahí viajan las teclas multimedia
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: mediaKeyCallback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            Env.log("teclas: no se pudo crear la captura")
            return
        }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        active = true
        Env.log("teclas: captura activa")
    }

    private func remove() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        active = false
        Env.log("teclas: captura quitada")
    }

    /// Devuelve true si la tecla se ha atendido aquí y macOS ya no debe verla.
    fileprivate func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return false }
        let code = (ns.data1 & 0xFFFF_0000) >> 16
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        let key: Key
        switch code {
        case 0: key = .volumeUp
        case 1: key = .volumeDown
        case 7: key = .mute
        case 2: key = .brightnessUp
        case 3: key = .brightnessDown
        default: return false
        }
        // Con Opción (abre los ajustes de Sonido o Pantallas), Control o Comando, la tecla es de macOS.
        let flags = event.flags
        let fine = flags.contains(.maskShift) && flags.contains(.maskAlternate)
        if flags.contains(.maskControl) || flags.contains(.maskCommand) || (flags.contains(.maskAlternate) && !fine) { return false }
        guard Settings.shared.v.hideSystemHUD, Settings.shared.isOn(.volume) else { return false }
        if !down { return canHandle(key) }
        return perform(key, fine: fine)
    }

    private func canHandle(_ key: Key) -> Bool {
        switch key {
        case .volumeUp, .volumeDown: return volumeAddress() != nil
        case .mute: return muteAddress() != nil
        case .brightnessUp, .brightnessDown: return readBrightness() != nil
        }
    }

    /// Aplica el cambio como lo haría macOS: 16 pasos (64 con Mayúsculas + Opción).
    @discardableResult
    func perform(_ key: Key, fine: Bool = false) -> Bool {
        let steps: Float = fine ? 64 : 16
        switch key {
        case .volumeUp, .volumeDown:
            guard let (device, address) = volumeAddress(), let current = getFloat(device, address) else { return false }
            let next = min(max(((current * steps).rounded() + (key == .volumeUp ? 1 : -1)) / steps, 0), 1)
            guard setFloat(device, address, next) else { return false }
            if let (d, m) = muteAddress() { setUInt(d, m, next <= 0.001 ? 1 : 0) }
            return true
        case .mute:
            guard let (device, address) = muteAddress(), let muted = getUInt(device, address) else { return false }
            return setUInt(device, address, muted == 0 ? 1 : 0)
        case .brightnessUp, .brightnessDown:
            guard let brightness, let current = readBrightness() else { return false }
            let next = min(max(((current * steps).rounded() + (key == .brightnessUp ? 1 : -1)) / steps, 0), 1)
            guard brightness.set(CGMainDisplayID(), next) == 0 else { return false }
            onBrightness()
            return true
        }
    }

    private func readBrightness() -> Float? {
        guard let brightness else { return nil }
        var value: Float = 0
        return brightness.get(CGMainDisplayID(), &value) == 0 ? value : nil
    }

    // MARK: Audio

    private var outputDevice: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    private func settable(_ selector: AudioObjectPropertySelector) -> (AudioDeviceID, AudioObjectPropertyAddress)? {
        let device = outputDevice
        guard device != 0 else { return nil }
        var a = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                           mElement: kAudioObjectPropertyElementMain)
        var can: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &a), AudioObjectIsPropertySettable(device, &a, &can) == noErr, can.boolValue else { return nil }
        return (device, a)
    }

    private func volumeAddress() -> (AudioDeviceID, AudioObjectPropertyAddress)? {
        settable(AudioObjectPropertySelector(0x766D_7663)) ?? settable(kAudioDevicePropertyVolumeScalar)   // 'vmvc'
    }

    private func muteAddress() -> (AudioDeviceID, AudioObjectPropertyAddress)? { settable(kAudioDevicePropertyMute) }

    private func getFloat(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress) -> Float? {
        var a = address
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func setFloat(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress, _ value: Float) -> Bool {
        var a = address
        var v = Float32(value)
        return AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
    }

    private func getUInt(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress) -> UInt32? {
        var a = address
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &size, &value) == noErr ? value : nil
    }

    @discardableResult
    private func setUInt(_ device: AudioDeviceID, _ address: AudioObjectPropertyAddress, _ value: UInt32) -> Bool {
        var a = address
        var v = value
        return AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let keys = Unmanaged<MediaKeys>.fromOpaque(refcon).takeUnretainedValue()
    // La captura vive en el bucle principal, así que esto ya corre en el hilo principal.
    let swallowed = MainActor.assumeIsolated { keys.handle(type: type, event: event) }
    return swallowed ? nil : Unmanaged.passUnretained(event)
}

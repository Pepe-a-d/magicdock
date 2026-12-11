import SwiftUI

/// Un aviso breve: la isla baja un momento a enseñarlo y se recoge sola.
struct Notice: Identifiable, Equatable {
    var id = UUID()
    var feature: Feature
    /// Avisos del mismo tipo se actualizan en el sitio en vez de reaparecer (volumen, brillo).
    var kind = ""
    var symbol: String
    /// Si existe, el icono cambia a este un instante después (candado que se abre).
    var symbolAfter: String?
    var image: NSImage?
    var title: String
    var subtitle = ""
    /// Texto corto para el tamaño pequeño, que solo usa las alas del notch.
    var short = ""
    var tint: Color
    var progress: Double?
    var accessory: String?
    var actionLabel: String?
    var action: (() -> Void)?
    var dragURL: URL?

    var interactive: Bool { action != nil || dragURL != nil }

    static func == (a: Notice, b: Notice) -> Bool {
        a.id == b.id && a.symbol == b.symbol && a.title == b.title && a.subtitle == b.subtitle
            && a.short == b.short && a.progress == b.progress && a.image === b.image
    }
}

@MainActor
final class NoticeCenter: ObservableObject {
    static let shared = NoticeCenter()
    @Published private(set) var current: Notice?
    private var work: DispatchWorkItem?
    private var held = false

    func post(_ notice: Notice) {
        guard Settings.shared.isOn(notice.feature) else { return }
        var n = notice
        if let c = current, !n.kind.isEmpty, c.kind == n.kind { n.id = c.id }
        current = n
        Env.log("aviso: \(n.feature.rawValue) | \(n.title) | \(n.subtitle) | \(n.short)")
        if !held { schedule(Settings.shared.v.noticeDuration) }
    }

    /// Sustituye el aviso actual solo si es del mismo tipo (para completarlo después).
    func update(kind: String, _ change: (inout Notice) -> Void) {
        guard var c = current, c.kind == kind else { return }
        change(&c)
        current = c
    }

    /// Con el ratón encima, el aviso no se va (para poder pulsar su botón).
    func hold(_ on: Bool) {
        guard held != on else { return }
        held = on
        if on { work?.cancel() } else if current != nil { schedule(1.0) }
    }

    func dismiss() {
        work?.cancel()
        held = false
        current = nil
    }

    private func schedule(_ seconds: Double) {
        work?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, !self.held else { return }
            self.current = nil
        }
        work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }
}

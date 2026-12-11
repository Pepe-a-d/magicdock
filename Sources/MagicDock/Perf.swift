import Foundation

/// Medidor para MAGICDOCK_REGISTRO: mientras dura una animación, un temporizador
/// salta 120 veces por segundo en el hilo principal. Si el hilo se queda ocupado,
/// el salto llega tarde: ese retraso es el tirón que se ve en pantalla.
@MainActor
enum Perf {
    static let enabled = Env.vars["MAGICDOCK_REGISTRO"] != nil
    private static var bodies = 0
    private static var marks: [String: CFAbsoluteTime] = [:]

    /// Cuenta cada vez que SwiftUI recalcula la vista principal.
    static func body() { if enabled { bodies += 1 } }

    static func mark(_ name: String) { if enabled { marks[name] = CFAbsoluteTimeGetCurrent() } }

    static func since(_ name: String, _ label: String) {
        guard enabled, let start = marks.removeValue(forKey: name) else { return }
        Env.log(String(format: "rendimiento: %@ %.0f ms", label, (CFAbsoluteTimeGetCurrent() - start) * 1000))
    }

    static func watch(_ label: String, seconds: Double = 0.9) {
        guard enabled else { return }
        let start = CFAbsoluteTimeGetCurrent()
        var last = start
        var worst = 0.0, slow = 0, lost = 0.0
        let before = bodies
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { timer in
            let now = CFAbsoluteTimeGetCurrent()
            let gap = (now - last) * 1000
            last = now
            worst = max(worst, gap)
            if gap > 17 { slow += 1; lost += gap - 8.3 }
            if now - start > seconds {
                timer.invalidate()
                MainActor.assumeIsolated {
                    Env.log(String(format: "rendimiento: %@ | peor parón %.0f ms | parones >17 ms: %d | tiempo perdido %.0f ms | recálculos %d",
                                   label, worst, slow, lost, bodies - before))
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }
}

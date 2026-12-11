import Foundation

struct TaskItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var done = false
    var created = Date()
}

/// Tareas rápidas, guardadas en un JSON en Application Support.
@MainActor
final class TaskStore: ObservableObject {
    @Published private(set) var items: [TaskItem] = []
    private let fileURL: URL

    init() {
        let dir: URL
        if let custom = ProcessInfo.processInfo.environment["MAGICDOCK_DATOS"] {
            dir = URL(fileURLWithPath: custom, isDirectory: true)
        } else {
            dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("MagicDock", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("tareas.json")
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([TaskItem].self, from: data) {
            items = saved
        }
    }

    var pendingCount: Int { items.filter { !$0.done }.count }
    var hasDone: Bool { items.contains { $0.done } }

    /// Pendientes primero (las nuevas arriba), hechas al final.
    var sorted: [TaskItem] {
        items.filter { !$0.done }.sorted { $0.created > $1.created }
            + items.filter { $0.done }.sorted { $0.created > $1.created }
    }

    func add(_ title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        items.append(TaskItem(title: clean))
        save()
    }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
        save()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clearDone() {
        items.removeAll { $0.done }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

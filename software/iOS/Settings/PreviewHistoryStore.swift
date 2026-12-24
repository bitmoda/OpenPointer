import Combine
import Foundation

struct PreviewHistoryItem: Codable, Equatable, Identifiable {
    var id: UUID
    var text: String
    var mode: String
    var updatedAt: Date

    var insertMode: TextInsertMode {
        mode == TextInsertMode.replace.rawValue ? .replace : .type
    }
}

@MainActor
final class PreviewHistoryStore: ObservableObject {
    @Published private(set) var items: [PreviewHistoryItem] = []

    private let defaults: UserDefaults
    private let key = "previewHistory"
    private let limit = 40

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        items = load()
    }

    func item(id: UUID) -> PreviewHistoryItem? {
        items.first { $0.id == id }
    }

    @discardableResult
    func upsert(id: UUID?, text: String, mode: TextInsertMode) -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return id
        }
        let now = Date()
        if let id, let index = items.firstIndex(where: { $0.id == id }) {
            items[index].text = trimmed
            items[index].mode = mode.rawValue
            items[index].updatedAt = now
            let updated = items.remove(at: index)
            items.insert(updated, at: 0)
            save()
            return id
        }
        let created = PreviewHistoryItem(id: UUID(), text: trimmed, mode: mode.rawValue, updatedAt: now)
        items.insert(created, at: 0)
        if items.count > limit {
            items = Array(items.prefix(limit))
        }
        save()
        return created.id
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    private func load() -> [PreviewHistoryItem] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([PreviewHistoryItem].self, from: data)) ?? []
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(items), forKey: key)
    }
}

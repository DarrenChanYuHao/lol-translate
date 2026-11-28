import Foundation

/// Thread-safe LRU cache for translated chat phrases to avoid redundant translations.
public actor TranslationCache {
    private struct Key: Hashable {
        let sourceLanguage: SEALanguage
        let normalizedText: String
    }

    private var storage: [Key: String] = [:]
    private var accessOrder: [Key] = []
    private let capacity: Int

    public init(capacity: Int = 500) {
        self.capacity = max(1, capacity)
    }

    public func get(source: SEALanguage, text: String) -> String? {
        let key = Key(sourceLanguage: source, normalizedText: Self.normalize(text))
        guard let value = storage[key] else { return nil }
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
            accessOrder.append(key)
        }
        return value
    }

    public func set(source: SEALanguage, text: String, translation: String) {
        let key = Key(sourceLanguage: source, normalizedText: Self.normalize(text))
        storage[key] = translation
        if let idx = accessOrder.firstIndex(of: key) {
            accessOrder.remove(at: idx)
        }
        accessOrder.append(key)

        while accessOrder.count > capacity {
            let evicted = accessOrder.removeFirst()
            storage.removeValue(forKey: evicted)
        }
    }

    public func clear() {
        storage.removeAll()
        accessOrder.removeAll()
    }

    public var count: Int {
        storage.count
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

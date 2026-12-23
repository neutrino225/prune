import Foundation

/// The last scan's results, kept so the app opens with them instead of scanning again.
struct SavedScan: Codable, Sendable {
    var date: Date
    var items: [ItemCategory: [Item]]
    var notes: [ItemCategory: String]
}

/// One clean-up the user ran.
struct CleanRecord: Codable, Sendable, Identifiable {
    struct Entry: Codable, Sendable {
        var title: String
        var subtitle: String
        var category: ItemCategory
        var freed: Int64
    }

    var id = UUID()
    var date: Date
    /// Bytes removed outright.
    var freed: Int64
    /// Bytes moved to the Trash.
    var trashed: Int64
    var entries: [Entry]
    var kept: Int
}

/// Free disk space at the time of a scan, for the trend over time.
struct SpaceSample: Codable, Sendable {
    var date: Date
    var free: Int64
}

struct History: Codable, Sendable {
    var cleans: [CleanRecord] = []
    var samples: [SpaceSample] = []

    var totalFreed: Int64 { cleans.reduce(0) { $0 + $1.freed + $1.trashed } }
}

/// Reads and writes Prune's own small files in Application Support.
struct Store: Sendable {
    let directory: URL

    static var standard: Store {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return Store(directory: base.appendingPathComponent("Prune", isDirectory: true))
    }

    func loadScan() -> SavedScan? { load("scan.json") }
    func save(_ scan: SavedScan) { write(scan, to: "scan.json") }
    func loadHistory() -> History { load("history.json") ?? History() }
    func save(_ history: History) { write(history, to: "history.json") }

    private func load<Value: Decodable>(_ name: String) -> Value? {
        guard let data = try? Data(contentsOf: directory.appendingPathComponent(name)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Value.self, from: data)
    }

    private func write(_ value: some Encodable, to name: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }
}

import Foundation
import Combine

@MainActor
final class SettingsStore: ObservableObject {
    @Published var settings: AppSettings {
        didSet { saveSettings() }
    }
    @Published var history: [OrganizeBatch] {
        didSet { saveHistory() }
    }

    private let appSupportURL: URL
    private let settingsURL: URL
    private let historyURL: URL
    private let maxHistoryCount = 20

    init(directory: URL? = nil) {
        let baseDir = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first!
            .appendingPathComponent("KlasorEylemim", isDirectory: true)
        self.appSupportURL = baseDir
        self.settingsURL = baseDir.appendingPathComponent("settings.json")
        self.historyURL = baseDir.appendingPathComponent("history.json")

        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)

        self.settings = Self.loadJSON(AppSettings.self, from: settingsURL) ?? .default()
        self.history = Self.loadJSON([OrganizeBatch].self, from: historyURL) ?? []
    }

    func recordBatch(_ batch: OrganizeBatch) {
        guard !batch.records.isEmpty else { return }
        history.insert(batch, at: 0)
        if history.count > maxHistoryCount {
            history = Array(history.prefix(maxHistoryCount))
        }
    }

    func removeBatch(id: UUID) {
        history.removeAll { $0.id == id }
    }

    func resetRulesToDefaults() {
        settings.rules = FolderRule.defaults
    }

    private func saveSettings() {
        Self.writeJSON(settings, to: settingsURL)
    }

    private func saveHistory() {
        Self.writeJSON(history, to: historyURL)
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private static func writeJSON<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

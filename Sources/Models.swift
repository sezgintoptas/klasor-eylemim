import Foundation

struct FolderRule: Codable, Identifiable, Equatable {
    var id: UUID
    var folderName: String
    var extensions: [String]
    var isEnabled: Bool

    init(id: UUID = UUID(), folderName: String, extensions: [String], isEnabled: Bool = true) {
        self.id = id
        self.folderName = folderName
        self.extensions = extensions
        self.isEnabled = isEnabled
    }

    static let defaults: [FolderRule] = [
        FolderRule(folderName: "PDF", extensions: ["pdf"]),
        FolderRule(folderName: "Excel", extensions: ["xls", "xlsx", "csv", "ods", "numbers"]),
        FolderRule(folderName: "Görseller", extensions: [
            "png", "jpg", "jpeg", "webp", "gif", "svg", "tiff", "tif",
            "bmp", "ico", "heic", "heif", "raw", "cr2", "nef", "psd", "ai", "eps"
        ]),
        FolderRule(folderName: "Video", extensions: ["mp4", "mov", "avi", "mkv", "wmv", "flv", "webm", "m4v"]),
        FolderRule(folderName: "Müzik", extensions: ["mp3", "wav", "aac", "flac", "ogg", "wma", "m4a", "aiff", "alac"]),
        FolderRule(folderName: "Arşiv", extensions: ["zip", "rar", "7z", "tar", "gz", "bz2", "xz", "tgz"]),
        FolderRule(folderName: "Sunum", extensions: ["ppt", "pptx", "key", "odp"]),
        FolderRule(folderName: "Word", extensions: ["doc", "docx", "odt", "rtf", "pages"]),
        FolderRule(folderName: "Kod", extensions: [
            "htm", "html", "css", "js", "ts", "jsx", "tsx", "php", "xml", "json",
            "py", "rb", "java", "swift", "c", "cpp", "h", "sh", "sql", "yaml", "yml",
            "sass", "scss", "less"
        ]),
        FolderRule(folderName: "Metin", extensions: ["txt", "md", "log", "cfg", "ini", "conf", "resolved"]),
        FolderRule(folderName: "Yazılım", extensions: ["dmg", "pkg", "app", "iso", "msi", "deb", "rpm", "exe"]),
        FolderRule(folderName: "Sertifika", extensions: ["der", "pem", "crt", "cer", "p12", "pfx", "key", "csr"]),
        FolderRule(folderName: "Diğer", extensions: [])
    ]
}

struct MoveRecord: Codable, Equatable, Identifiable {
    var id: UUID = UUID()
    let originalPath: String
    let movedPath: String
    let timestamp: Date
}

struct OrganizeBatch: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    let date: Date
    let records: [MoveRecord]
}

struct OrganizeResult {
    let movedCount: Int
    let skippedCount: Int
    let errorCount: Int
    let batch: OrganizeBatch?

    var summaryMessage: String {
        var parts = ["\(movedCount) dosya düzenlendi"]
        if skippedCount > 0 {
            parts.append("\(skippedCount) atlandı")
        }
        if errorCount > 0 {
            parts.append("\(errorCount) hata")
        }
        return parts.joined(separator: ", ")
    }
}

struct AppSettings: Codable, Equatable {
    var rules: [FolderRule]
    var appendTimestamp: Bool
    var autoOrganizeEnabled: Bool
    var targetFolderPaths: [String]
    var hasCompletedOnboarding: Bool
    var githubRepo: String
    var selectedIcon: String

    init(
        rules: [FolderRule],
        appendTimestamp: Bool,
        autoOrganizeEnabled: Bool,
        targetFolderPaths: [String],
        hasCompletedOnboarding: Bool,
        githubRepo: String,
        selectedIcon: String = "🍒"
    ) {
        self.rules = rules
        self.appendTimestamp = appendTimestamp
        self.autoOrganizeEnabled = autoOrganizeEnabled
        self.targetFolderPaths = targetFolderPaths
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.githubRepo = githubRepo
        self.selectedIcon = selectedIcon
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = Self.default()
        rules = try container.decodeIfPresent([FolderRule].self, forKey: .rules) ?? defaults.rules
        appendTimestamp = try container.decodeIfPresent(Bool.self, forKey: .appendTimestamp) ?? defaults.appendTimestamp
        autoOrganizeEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoOrganizeEnabled) ?? defaults.autoOrganizeEnabled
        targetFolderPaths = try container.decodeIfPresent([String].self, forKey: .targetFolderPaths) ?? defaults.targetFolderPaths
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? defaults.hasCompletedOnboarding
        githubRepo = try container.decodeIfPresent(String.self, forKey: .githubRepo) ?? defaults.githubRepo
        selectedIcon = try container.decodeIfPresent(String.self, forKey: .selectedIcon) ?? "🍒"
    }

    static func `default`() -> AppSettings {
        let downloads = FileManager.default
            .urls(for: .downloadsDirectory, in: .userDomainMask)
            .first?.path ?? (NSHomeDirectory() + "/Downloads")
        return AppSettings(
            rules: FolderRule.defaults,
            appendTimestamp: true,
            autoOrganizeEnabled: false,
            targetFolderPaths: [downloads],
            hasCompletedOnboarding: false,
            githubRepo: "sezgintoptas/klasor-eylemim",
            selectedIcon: "🍒"
        )
    }

    var primaryTargetFolderURL: URL {
        let path = targetFolderPaths.first ?? (NSHomeDirectory() + "/Downloads")
        return URL(fileURLWithPath: path, isDirectory: true)
    }
}

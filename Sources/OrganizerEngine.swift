import Foundation

enum OrganizerEngine {
    private static let incompleteExtensions: Set<String> = [
        "crdownload", "part", "download", "partial", "tmp", "opdownload"
    ]

    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "dd.MM.yyyy-HH.mm"
        return formatter
    }()

    static func organize(
        folderURL: URL,
        rules: [FolderRule],
        appendTimestamp: Bool,
        now: Date = Date()
    ) -> OrganizeResult {
        let fm = FileManager.default
        let items: [URL]
        do {
            items = try fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
                options: []
            )
        } catch {
            return OrganizeResult(movedCount: 0, skippedCount: 0, errorCount: 1, batch: nil)
        }

        let timestampString = timestampFormatter.string(from: now)
        var movedCount = 0
        var skippedCount = 0
        var errorCount = 0
        var records: [MoveRecord] = []

        let rootStandardized = folderURL.standardizedFileURL.path
        let rootPrefix = rootStandardized.hasSuffix("/") ? rootStandardized : rootStandardized + "/"

        for itemURL in items {
            let name = itemURL.lastPathComponent
            if shouldSkip(name: name, url: itemURL, fileManager: fm) {
                if !isRegularSubdirectory(itemURL) {
                    skippedCount += 1
                }
                continue
            }

            let targetFolderName = sanitizeFolderName(resolveFolderName(for: itemURL, rules: rules))
            let targetDirURL = folderURL.appendingPathComponent(targetFolderName, isDirectory: true)
            guard targetDirURL.standardizedFileURL.path.hasPrefix(rootPrefix) else {
                errorCount += 1
                continue
            }

            do {
                if !fm.fileExists(atPath: targetDirURL.path) {
                    try fm.createDirectory(at: targetDirURL, withIntermediateDirectories: true)
                }

                let destinationURL = uniqueDestinationURL(
                    for: itemURL,
                    in: targetDirURL,
                    appendTimestamp: appendTimestamp,
                    timestamp: timestampString,
                    fileManager: fm
                )
                try fm.moveItem(at: itemURL, to: destinationURL)
                records.append(MoveRecord(
                    originalPath: itemURL.path,
                    movedPath: destinationURL.path,
                    timestamp: now
                ))
                movedCount += 1
            } catch {
                errorCount += 1
            }
        }

        let batch = records.isEmpty ? nil : OrganizeBatch(date: now, records: records)
        return OrganizeResult(
            movedCount: movedCount,
            skippedCount: skippedCount,
            errorCount: errorCount,
            batch: batch
        )
    }

    static func undo(batch: OrganizeBatch) -> (restored: Int, skipped: Int, errors: Int) {
        let fm = FileManager.default
        var restored = 0
        var skipped = 0
        var errors = 0

        for record in batch.records.reversed() {
            let sourceURL = URL(fileURLWithPath: record.movedPath)
            let destinationURL = URL(fileURLWithPath: record.originalPath)

            guard fm.fileExists(atPath: sourceURL.path) else {
                skipped += 1
                continue
            }
            guard !fm.fileExists(atPath: destinationURL.path) else {
                skipped += 1
                continue
            }

            do {
                let parent = destinationURL.deletingLastPathComponent()
                if !fm.fileExists(atPath: parent.path) {
                    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
                }
                try fm.moveItem(at: sourceURL, to: destinationURL)
                restored += 1
            } catch {
                errors += 1
            }
        }
        return (restored, skipped, errors)
    }

    static func resolveFolderName(for fileURL: URL, rules: [FolderRule]) -> String {
        let ext = fileURL.pathExtension.lowercased()

        if ext == "key" {
            if isKeynotePresentation(fileURL) {
                return activeFolderName(matching: "Sunum", in: rules) ?? "Diğer"
            }
            if isPrivateKeyFile(fileURL) {
                return activeFolderName(matching: "Sertifika", in: rules) ?? "Diğer"
            }
        }

        for rule in rules where rule.isEnabled {
            let normalized = rule.extensions.map { $0.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) }
            if !ext.isEmpty && normalized.contains(ext) {
                return sanitizeFolderName(rule.folderName)
            }
        }

        return activeFolderName(matching: "Diğer", in: rules) ?? "Diğer"
    }

    static func sanitizeFolderName(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." || cleaned.contains("..") {
            return "Diğer"
        }
        cleaned = cleaned.replacingOccurrences(of: "/", with: "-")
        cleaned = cleaned.replacingOccurrences(of: "\\", with: "-")
        cleaned = cleaned.replacingOccurrences(of: ":", with: "-")
        cleaned = cleaned.components(separatedBy: .controlCharacters).joined()
        while cleaned.hasPrefix(".") {
            cleaned.removeFirst()
        }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." || cleaned.contains("..") {
            return "Diğer"
        }
        return cleaned
    }

    private static func activeFolderName(matching name: String, in rules: [FolderRule]) -> String? {
        rules.first { $0.isEnabled && $0.folderName == name }?.folderName
    }

    private static func isKeynotePresentation(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            return true
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let header = (try? handle.read(upToCount: 4)) ?? Data()
        return header.starts(with: [0x50, 0x4B, 0x03, 0x04]) // ZIP archive used by Keynote
    }

    private static func isPrivateKeyFile(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        let data = (try? handle.read(upToCount: 256)) ?? Data()
        guard let snippet = String(data: data, encoding: .utf8) else { return false }
        return snippet.contains("-----BEGIN") || snippet.contains("PRIVATE KEY")
    }

    private static func shouldSkip(name: String, url: URL, fileManager: FileManager) -> Bool {
        if name.hasPrefix(".") || name.hasPrefix("~$") {
            return true
        }
        if isRegularSubdirectory(url) {
            return true
        }
        let ext = url.pathExtension.lowercased()
        if incompleteExtensions.contains(ext) {
            return true
        }
        return !fileManager.fileExists(atPath: url.path)
    }

    private static func isRegularSubdirectory(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
              values.isDirectory == true else {
            return false
        }
        return values.isPackage != true
    }

    private static func uniqueDestinationURL(
        for sourceURL: URL,
        in targetDir: URL,
        appendTimestamp: Bool,
        timestamp: String,
        fileManager: FileManager
    ) -> URL {
        let originalName = sourceURL.lastPathComponent
        let ext = sourceURL.pathExtension
        let baseName: String
        if !ext.isEmpty && originalName.count > ext.count + 1 {
            baseName = String(originalName.dropLast(ext.count + 1))
        } else {
            baseName = originalName
        }

        let initialStem = appendTimestamp ? "\(baseName)_\(timestamp)" : baseName
        var candidate = targetDir.appendingPathComponent(ext.isEmpty ? initialStem : "\(initialStem).\(ext)")
        var counter = 1

        while fileManager.fileExists(atPath: candidate.path) {
            let stem = "\(initialStem)_\(counter)"
            candidate = targetDir.appendingPathComponent(ext.isEmpty ? stem : "\(stem).\(ext)")
            counter += 1
        }
        return candidate
    }
}

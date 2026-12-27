import AppKit
import CryptoKit
import Foundation

struct UpdateReleaseInfo: Equatable {
    let version: String
    let pageURL: URL
    let notes: String
    let zipURL: URL?
    let checksumURL: URL?
}

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(current: String)
    case available(UpdateReleaseInfo)
    case downloading(version: String)
    case installing(version: String)
    case noReleaseYet
    case failed(message: String)
}

@MainActor
final class UpdateChecker: ObservableObject {
    @Published var status: UpdateStatus = .idle

    static let expectedBundleID = "com.sezgintoptas.klasoreylemim"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1.2"
    }

    private struct GitHubAsset: Decodable {
        let name: String
        let browser_download_url: String
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [GitHubAsset]?
    }

    func check(repoSlug: String) async {
        let cleaned = repoSlug.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.contains("/") else {
            status = .failed(message: "Depo adresi geçersiz.")
            return
        }

        status = .checking
        guard let apiURL = URL(string: "https://api.github.com/repos/\(cleaned)/releases/latest") else {
            status = .failed(message: "Bağlantı oluşturulamadı.")
            return
        }

        var request = URLRequest(url: apiURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("KlasorEylemim/\(Self.currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                status = .failed(message: "Sunucudan yanıt alınamadı.")
                return
            }
            if http.statusCode == 404 {
                status = .noReleaseYet
                return
            }
            guard (200...299).contains(http.statusCode) else {
                status = .failed(message: "Güncelleme sunucusu yanıt verdi: \(http.statusCode)")
                return
            }

            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remoteVersion = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let localVersion = Self.currentVersion

            guard Self.isVersion(remoteVersion, newerThan: localVersion),
                  let pageURL = URL(string: release.html_url) else {
                status = .upToDate(current: localVersion)
                return
            }

            let assets = release.assets ?? []
            let zipAsset = assets.first { $0.name.lowercased().hasSuffix(".zip") }
            let checksumAsset = zipAsset.flatMap { zip in
                assets.first { $0.name.lowercased() == "\(zip.name.lowercased()).sha256" }
            } ?? assets.first { $0.name.lowercased().hasSuffix(".sha256") }

            let info = UpdateReleaseInfo(
                version: remoteVersion,
                pageURL: pageURL,
                notes: release.body ?? "",
                zipURL: zipAsset.flatMap { URL(string: $0.browser_download_url) },
                checksumURL: checksumAsset.flatMap { URL(string: $0.browser_download_url) }
            )
            status = .available(info)
        } catch {
            status = .failed(message: "Bağlantı hatası: \(error.localizedDescription)")
        }
    }

    func installUpdate(_ info: UpdateReleaseInfo) async {
        guard let zipURL = info.zipURL else {
            NSWorkspace.shared.open(info.pageURL)
            return
        }

        let currentAppURL = Bundle.main.bundleURL
        guard currentAppURL.pathExtension == "app" else {
            status = .failed(message: "Uygulama paketi dışından güncelleme yapılamaz.")
            return
        }

        status = .downloading(version: info.version)
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("KlasorEylemimUpdate-\(UUID().uuidString)", isDirectory: true)

        do {
            try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let localZipURL = stagingDir.appendingPathComponent("update.zip")

            let (zipData, zipResponse) = try await URLSession.shared.data(from: zipURL)
            guard let http = zipResponse as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                try? fm.removeItem(at: stagingDir)
                status = .failed(message: "Güncelleme paketi indirilemedi.")
                return
            }

            if let checksumURL = info.checksumURL {
                let (checksumData, csResponse) = try await URLSession.shared.data(from: checksumURL)
                guard let csHTTP = csResponse as? HTTPURLResponse, (200...299).contains(csHTTP.statusCode),
                      let expectedHash = Self.parseSHA256(from: String(decoding: checksumData, as: UTF8.self)),
                      Self.sha256Hex(of: zipData) == expectedHash else {
                    try? fm.removeItem(at: stagingDir)
                    status = .failed(message: "Paket bütünlük doğrulaması başarısız oldu.")
                    return
                }
            }

            try zipData.write(to: localZipURL, options: .atomic)
            status = .installing(version: info.version)

            let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            guard Self.runProcess("/usr/bin/ditto", ["-xk", localZipURL.path, extractDir.path]) else {
                try? fm.removeItem(at: stagingDir)
                status = .failed(message: "Güncelleme paketi açılamadı.")
                return
            }

            guard let newAppURL = Self.findAppBundle(in: extractDir),
                  let newBundle = Bundle(url: newAppURL),
                  newBundle.bundleIdentifier == Self.expectedBundleID else {
                try? fm.removeItem(at: stagingDir)
                status = .failed(message: "İndirilen pakette geçerli uygulama bulunamadı.")
                return
            }

            let pid = ProcessInfo.processInfo.processIdentifier
            let scriptURL = stagingDir.appendingPathComponent("apply_update.sh")
            let backupURL = stagingDir.appendingPathComponent("backup.app")
            let needsAdmin = !fm.isWritableFile(atPath: currentAppURL.path)

            if needsAdmin {
                let adminCmd = """
                rm -rf '\(Self.singleQuoteEscape(backupURL.path))' && \
                mv '\(Self.singleQuoteEscape(currentAppURL.path))' '\(Self.singleQuoteEscape(backupURL.path))' && \
                if mv '\(Self.singleQuoteEscape(newAppURL.path))' '\(Self.singleQuoteEscape(currentAppURL.path))'; then \
                  xattr -dr com.apple.quarantine '\(Self.singleQuoteEscape(currentAppURL.path))' 2>/dev/null || true; \
                  rm -rf '\(Self.singleQuoteEscape(stagingDir.path))'; \
                else \
                  mv '\(Self.singleQuoteEscape(backupURL.path))' '\(Self.singleQuoteEscape(currentAppURL.path))'; \
                  exit 1; \
                fi
                """
                let appleScript = "do shell script \"\(Self.appleScriptEscape(adminCmd))\" with administrator privileges"
                let ok = Self.runProcess("/usr/bin/osascript", ["-e", appleScript])
                guard ok else {
                    try? fm.removeItem(at: stagingDir)
                    status = .failed(message: "Yönetici izni verilmediği için güncelleme iptal edildi.")
                    return
                }
                _ = Self.runProcess("/usr/bin/open", ["-n", currentAppURL.path, "--args", "--open-settings"])
                NSApplication.shared.terminate(nil)
                return
            }

            let script = """
            #!/bin/sh
            PID="\(pid)"
            TARGET="\(Self.shellEscape(currentAppURL.path))"
            SOURCE="\(Self.shellEscape(newAppURL.path))"
            BACKUP="\(Self.shellEscape(backupURL.path))"
            STAGING="\(Self.shellEscape(stagingDir.path))"

            while kill -0 "$PID" 2>/dev/null; do
              sleep 0.2
            done

            rm -rf "$BACKUP"
            if mv "$TARGET" "$BACKUP" && mv "$SOURCE" "$TARGET"; then
              xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null || true
              rm -rf "$STAGING"
            elif [ -d "$BACKUP" ] && [ ! -d "$TARGET" ]; then
              mv "$BACKUP" "$TARGET"
            fi
            /usr/bin/open -n "$TARGET" --args --open-settings
            """
            try script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = ["-c", "/usr/bin/nohup \"\(Self.shellEscape(scriptURL.path))\" >/dev/null 2>&1 &"]
            try process.run()
            NSApplication.shared.terminate(nil)
        } catch {
            try? fm.removeItem(at: stagingDir)
            status = .failed(message: "Güncelleme hatası: \(error.localizedDescription)")
        }
    }

    static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func parseSHA256(from text: String) -> String? {
        let token = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .first?
            .lowercased()
        guard let token, token.count == 64, token.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return token
    }

    static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let leftParts = lhs.split(separator: ".").map { Int($0) ?? 0 }
        let rightParts = rhs.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(leftParts.count, rightParts.count)

        for idx in 0..<count {
            let l = idx < leftParts.count ? leftParts[idx] : 0
            let r = idx < rightParts.count ? rightParts[idx] : 0
            if l != r { return l > r }
        }
        return false
    }

    private static func findAppBundle(in directory: URL) -> URL? {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        return items.first { $0.pathExtension == "app" }
    }

    private static func runProcess(_ path: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    private static func shellEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func singleQuoteEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "'\\''")
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}

import Foundation

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate(current: String)
    case available(version: String, url: URL, notes: String)
    case noReleaseYet
    case failed(message: String)
}

@MainActor
final class UpdateChecker: ObservableObject {
    @Published var status: UpdateStatus = .idle

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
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

            if Self.isVersion(remoteVersion, newerThan: localVersion),
               let pageURL = URL(string: release.html_url) {
                status = .available(
                    version: remoteVersion,
                    url: pageURL,
                    notes: release.body ?? ""
                )
            } else {
                status = .upToDate(current: localVersion)
            }
        } catch {
            status = .failed(message: "Bağlantı hatası: \(error.localizedDescription)")
        }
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
}

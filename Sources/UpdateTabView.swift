import AppKit
import SwiftUI

struct UpdateTabView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var updateChecker: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox("Sürüm Bilgisi") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mevcut sürüm: \(UpdateChecker.currentVersion)")
                        .font(.headline)
                    HStack {
                        Text("GitHub deposu:")
                            .foregroundColor(.secondary)
                        TextField("kullanici/depo", text: $store.settings.githubRepo)
                            .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(.vertical, 4)
            }

            HStack {
                Button("Güncellemeleri Kontrol Et") {
                    Task { await updateChecker.check(repoSlug: store.settings.githubRepo) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
                Spacer()
            }

            statusView
            Spacer()
        }
    }

    private var isBusy: Bool {
        switch updateChecker.status {
        case .checking, .downloading, .installing:
            return true
        default:
            return false
        }
    }

    @ViewBuilder
    private var statusView: some View {
        switch updateChecker.status {
        case .idle:
            EmptyView()
        case .checking:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Kontrol ediliyor...")
            }
        case .downloading(let version):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Sürüm \(version) indiriliyor ve doğrulanıyor...")
            }
        case .installing(let version):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Sürüm \(version) kuruluyor, uygulama yeniden başlatılacak...")
            }
        case .upToDate(let current):
            Text("Uygulama güncel (\(current)).")
                .foregroundColor(.secondary)
        case .noReleaseYet:
            Text("Depoda henüz yayınlanmış bir sürüm paketi bulunmuyor.")
                .foregroundColor(.secondary)
        case .available(let info):
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Yeni sürüm hazır: \(info.version)")
                        .font(.headline)
                    HStack(spacing: 8) {
                        if info.zipURL != nil {
                            Button("Güncelle ve Yeniden Başlat") {
                                Task { await updateChecker.installUpdate(info) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Button("İndirme Sayfasını Aç") {
                            NSWorkspace.shared.open(info.pageURL)
                        }
                        Spacer()
                    }
                }
                .padding(4)
            }
        case .failed(let message):
            Text(message)
                .foregroundColor(.red)
        }
    }
}

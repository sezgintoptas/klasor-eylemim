import SwiftUI
import AppKit

private enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "Genel"
    case rules = "Kurallar"
    case icon = "Simge"
    case history = "Geçmiş"
    case update = "Güncelleme"

    var id: String { rawValue }
}

struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var updateChecker: UpdateChecker
    let onOrganizeNow: () -> String
    let onUndoLast: () -> String
    let onAutoModeChanged: (Bool) -> Void
    let onIconChanged: (String) -> Void

    @State private var selectedTab: SettingsTab = .general
    @State private var feedbackMessage: String?
    @State private var newRuleName: String = ""
    @State private var newRuleExtensions: String = ""
    @State private var launchAtLoginEnabled: Bool = LaunchAtLogin.isEnabled

    var body: some View {
        VStack(spacing: 16) {
            Picker("", selection: $selectedTab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch selectedTab {
                case .general:
                    generalTab
                case .rules:
                    rulesTab
                case .icon:
                    IconTabView(store: store, onIconChanged: onIconChanged)
                case .history:
                    historyTab
                case .update:
                    UpdateTabView(store: store, updateChecker: updateChecker)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(18)
        .frame(width: 620, height: 490)
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !store.settings.hasCompletedOnboarding {
                onboardingCard
            }

            GroupBox("Hedef Klasör") {
                HStack {
                    Image(systemName: "folder.fill")
                        .foregroundColor(.accentColor)
                    Text(store.settings.primaryTargetFolderURL.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Aç") {
                        NSWorkspace.shared.open(store.settings.primaryTargetFolderURL)
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox("Davranış") {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Dosya adına tarih ve saat ekle", isOn: $store.settings.appendTimestamp)
                    Text("Aynı isimli dosyaları farklı zamanlarda indirdiğinde çakışmayı önler.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Divider()

                    Toggle("Arka planda otomatik düzenle", isOn: Binding(
                        get: { store.settings.autoOrganizeEnabled },
                        set: { newValue in
                            store.settings.autoOrganizeEnabled = newValue
                            onAutoModeChanged(newValue)
                        }
                    ))
                    Text("Kapalıyken yalnızca kiraz simgesine bastığında çalışır. Açıldığında indirmesi biten yeni dosyaları sessizce ayırır.")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Divider()

                    Toggle("Oturum açılışında başlat", isOn: Binding(
                        get: { launchAtLoginEnabled },
                        set: { newValue in
                            if let error = LaunchAtLogin.setEnabled(newValue) {
                                feedbackMessage = error
                            } else {
                                launchAtLoginEnabled = LaunchAtLogin.isEnabled
                            }
                        }
                    ))
                }
                .padding(.vertical, 4)
            }

            HStack(spacing: 10) {
                Button("Şimdi Düzenle") {
                    feedbackMessage = onOrganizeNow()
                }
                .buttonStyle(.borderedProminent)

                Button("Son İşlemi Geri Al") {
                    feedbackMessage = onUndoLast()
                }
                .disabled(store.history.isEmpty)

                Spacer()

                if let message = feedbackMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            Text("İpucu: Ayarları her zaman kiraz simgesine Option tuşuyla tıklayarak açabilirsin.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var onboardingCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                Text("Finder Kısayol Kurulumu")
                    .font(.headline)
                Text("Command tuşuna basılı tutarak Uygulamalar klasöründeki kiraz simgesini herhangi bir Finder penceresinin üst araç çubuğuna sürükle. Sonraki güncellemelerde bu kısayol bozulmaz.")
                    .font(.callout)
                HStack {
                    Button("Uygulamalar Klasörünü Aç") {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
                    }
                    Spacer()
                    Button("Anladım") {
                        store.settings.hasCompletedOnboarding = true
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(4)
        }
    }

    private var rulesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach($store.settings.rules) { $rule in
                    HStack(spacing: 8) {
                        Toggle("", isOn: $rule.isEnabled)
                            .labelsHidden()
                        TextField("Klasör", text: $rule.folderName)
                            .frame(width: 110)
                            .textFieldStyle(.roundedBorder)
                            .disabled(rule.folderName == "Diğer")
                        TextField("Uzantılar (virgülle)", text: Binding(
                            get: { rule.extensions.joined(separator: ", ") },
                            set: { value in
                                rule.extensions = value
                                    .split(separator: ",")
                                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                                    .filter { !$0.isEmpty }
                            }
                        ))
                        .textFieldStyle(.roundedBorder)

                        Button(role: .destructive) {
                            store.settings.rules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .disabled(rule.folderName == "Diğer")
                    }
                }
            }
            .listStyle(.inset)

            HStack(spacing: 8) {
                TextField("Yeni klasör", text: $newRuleName)
                    .frame(width: 120)
                    .textFieldStyle(.roundedBorder)
                TextField("Uzantılar (ör. fig, sketch)", text: $newRuleExtensions)
                    .textFieldStyle(.roundedBorder)
                Button("Ekle") {
                    addRule()
                }
                .disabled(newRuleName.trimmingCharacters(in: .whitespaces).isEmpty)
                Button("Varsayılana Dön") {
                    store.resetRulesToDefaults()
                }
            }
        }
    }

    private var historyTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.history.isEmpty {
                Spacer()
                Text("Henüz kayıtlı bir düzenleme işlemi yok.")
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                Spacer()
            } else {
                List(store.history) { batch in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(batch.records.count) dosya taşındı")
                                .font(.body)
                            Text(batch.date.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if batch.id == store.history.first?.id {
                            Button("Geri Al") {
                                feedbackMessage = onUndoLast()
                            }
                        }
                    }
                }
            }
            if let message = feedbackMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func addRule() {
        let name = OrganizerEngine.sanitizeFolderName(newRuleName)
        guard !newRuleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let exts = newRuleExtensions
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        let insertIndex = store.settings.rules.firstIndex { $0.folderName == "Diğer" } ?? store.settings.rules.count
        store.settings.rules.insert(FolderRule(folderName: name, extensions: exts), at: insertIndex)
        newRuleName = ""
        newRuleExtensions = ""
    }
}

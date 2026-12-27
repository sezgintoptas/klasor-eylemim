import SwiftUI

struct IconTabView: View {
    @ObservedObject var store: SettingsStore
    let onIconChanged: (String) -> Void

    @State private var statusMessage: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Şeffaf arka planlı simge seçtiğinde Finder, Uygulamalar ve üst menü simgesi hemen güncellenir.")
                .font(.caption)
                .foregroundColor(.secondary)

            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(FruitIconOption.catalog) { option in
                        let isSelected = store.settings.selectedIcon == option.symbol
                        Button {
                            selectIcon(option)
                        } label: {
                            VStack(spacing: 4) {
                                Text(option.symbol)
                                    .font(.system(size: 32))
                                Text(option.label)
                                    .font(.system(size: 10))
                                    .lineLimit(1)
                                    .foregroundColor(isSelected ? .accentColor : .secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 68)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 2 : 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }

            HStack {
                if let message = statusMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Kiraza Dön") {
                    if let cherry = FruitIconOption.catalog.first {
                        selectIcon(cherry)
                    }
                }
                .disabled(store.settings.selectedIcon == "🍒")
            }
        }
    }

    private func selectIcon(_ option: FruitIconOption) {
        store.settings.selectedIcon = option.symbol
        let updated = AppIconManager.applyIcon(symbol: option.symbol)
        onIconChanged(option.symbol)
        if updated {
            statusMessage = "\(option.label) simgesi uygulandı. Araç çubuğunda değişim yeni Finder penceresinde görünür."
        } else {
            statusMessage = "Simge yalnızca bu oturumda güncellendi; Uygulamalar klasörüne yazma izni gerekiyor."
        }
    }
}

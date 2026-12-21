import SwiftUI
import UIKit

/// The icon picker (spec 4.10): curated SF Symbols, searchable, or any emoji.
struct IconPicker: View {
    @Binding var icon: String
    @Binding var chosen: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var tab = Kind.symbols
    @State private var search = ""
    @State private var emoji = ""

    enum Kind: Hashable {
        case symbols, emoji
    }

    /// Only symbols this iOS version has, in case a name changes.
    private static let available = SymbolCatalogue.entries.filter { UIImage(systemName: $0.name) != nil }

    private var results: [SymbolCatalogue.Entry] {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !query.isEmpty else { return Self.available }
        return Self.available.filter { $0.words.contains(query) || $0.name.contains(query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Icon type", selection: $tab) {
                Text("Symbols").tag(Kind.symbols)
                Text("Emoji").tag(Kind.emoji)
            }
            .pickerStyle(.segmented)
            .padding()

            switch tab {
            case .symbols:
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                        ForEach(results) { entry in
                            let selected = icon == "sf:" + entry.name
                            Button {
                                pick("sf:" + entry.name)
                            } label: {
                                Image(systemName: entry.name)
                                    .font(.title2)
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 52, height: 52)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.2) : Color(.secondarySystemGroupedBackground),
                                        in: .rect(cornerRadius: 12)
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(entry.words.split(separator: " ").first.map(String.init) ?? entry.name))
                        }
                    }
                    .padding(.horizontal)
                }
                .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search symbols")
            case .emoji:
                VStack(spacing: 16) {
                    Text("Type or choose an emoji")
                        .foregroundStyle(.secondary)
                    EmojiField(text: $emoji)
                        .frame(width: 96, height: 96)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
                    Spacer()
                }
                .padding(.top, 24)
                .onChange(of: emoji) { _, value in
                    if let first = value.last, first.isEmoji {
                        pick("emoji:" + String(first))
                    }
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Icon")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func pick(_ value: String) {
        icon = value
        chosen = true
        dismiss()
    }
}

private extension Character {
    var isEmoji: Bool {
        unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value > 0x238C) }
    }
}

/// A text field that opens the system emoji keyboard (spec 4.10).
struct EmojiField: UIViewRepresentable {
    @Binding var text: String

    func makeUIView(context: Context) -> EmojiTextField {
        let field = EmojiTextField()
        field.font = .systemFont(ofSize: 56)
        field.textAlignment = .center
        field.tintColor = .clear
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .editingChanged)
        DispatchQueue.main.async { field.becomeFirstResponder() }
        return field
    }

    func updateUIView(_ field: EmojiTextField, context: Context) {
        if field.text != text { field.text = text }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        @objc func changed(_ field: UITextField) {
            // Keep only the last character typed.
            let last = field.text?.last.map(String.init) ?? ""
            field.text = last
            text.wrappedValue = last
        }
    }

    /// Asks iOS for the emoji keyboard.
    final class EmojiTextField: UITextField {
        override var textInputContextIdentifier: String? { "" }

        override var textInputMode: UITextInputMode? {
            UITextInputMode.activeInputModes.first { $0.primaryLanguage == "emoji" } ?? super.textInputMode
        }
    }
}

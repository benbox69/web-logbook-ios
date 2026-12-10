import SwiftUI

/// Nom et ville de l'aéroport saisi, ou avertissement s'il est inconnu du serveur
struct AirportHint: View {
    @Environment(AirportStore.self) private var airports
    let code: String

    var body: some View {
        if code.isEmpty {
            EmptyView()
        } else if let a = airports.airports[code] {
            Label("\(a.name) · \(a.city)", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
        } else if airports.unknown.contains(code) {
            Label("Inconnu du serveur : distance et nuit non calculables", systemImage: "questionmark.circle").font(.caption).foregroundStyle(.orange)
        }
    }
}

/// Suggestions cliquables sous un champ texte
struct ChipRow: View {
    let options: [String]
    let pick: (String) -> Void

    var body: some View {
        if !options.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(options, id: \.self) { option in
                        Button(option) { pick(option) }
                            .buttonStyle(.bordered).buttonBorderRadius()
                    }
                }
            }
        }
    }
}

private extension View {
    func buttonBorderRadius() -> some View { self.controlSize(.small).buttonBorderShape(.capsule) }
}

/// Durée saisie à la main (1:05, 1.5, 2). Une saisie illisible reste en rouge et bloque l'enregistrement.
struct DurationField: View {
    let title: LocalizedStringKey
    @Binding var minutes: Int
    @Binding var invalid: Set<String>
    let key: String
    var onUserEdit: () -> Void = {}

    @State private var text = ""
    @State private var bad = false
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent(title) {
            TextField("0:00", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .foregroundStyle(bad ? .red : .primary)
                .focused($focused)
                .onSubmit(commit)
                .accessibilityIdentifier("duration-\(key)")
        }
        .onAppear { text = display(minutes) }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: minutes) { _, new in
            if !focused { text = display(new); bad = false; invalid.remove(key) }
        }
    }

    private func display(_ m: Int) -> String { m > 0 ? "\(m / 60):\(String(format: "%02d", m % 60))" : "" }

    private func commit() {
        guard let m = Duration.parseInput(text) else { bad = true; invalid.insert(key); return }
        bad = false; invalid.remove(key)
        if m != minutes { minutes = m; onUserEdit() }
        text = display(m)
    }
}

/// Heure du jour saisie à la main (19:00, 1900, 9:05)
struct TimeField: View {
    let title: LocalizedStringKey
    @Binding var value: String
    @Binding var invalid: Set<String>
    let key: String

    @State private var text = ""
    @State private var bad = false
    @FocusState private var focused: Bool

    var body: some View {
        LabeledContent(title) {
            TextField("HH:MM", text: $text)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numbersAndPunctuation)
                .foregroundStyle(bad ? .red : .primary)
                .focused($focused)
                .onSubmit(commit)
                .accessibilityIdentifier("time-\(key)")
        }
        .onAppear { text = value }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
        .onChange(of: value) { _, new in if !focused { text = new; bad = false; invalid.remove(key) } }
    }

    private func commit() {
        guard let normalized = TimeOfDay.normalize(text) else { bad = true; invalid.insert(key); return }
        bad = false; invalid.remove(key)
        if normalized != value { value = normalized }
        text = normalized
    }
}

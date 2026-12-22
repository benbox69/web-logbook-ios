import SwiftUI

/// Création ou modification d'une règle de currency (mêmes champs que l'interface web)
struct CurrencyFormView: View {
    let title: LocalizedStringKey
    private let initial: CurrencyDraft
    @State private var draft: CurrencyDraft
    @State private var newCategory = ""
    @State private var saving = false
    @State private var showIssues = false
    @State private var errorMessage: String?
    @State private var confirmDiscard = false

    @Environment(\.dismiss) private var dismiss
    @Environment(ValidityStore.self) private var validity
    @Environment(AircraftStore.self) private var aircraftStore

    init(title: LocalizedStringKey, draft: CurrencyDraft) {
        self.title = title; initial = draft; _draft = State(initialValue: draft)
    }

    private var hasChanges: Bool { draft != initial }
    private var timeBased: Bool { ["days", "calendar_months", "calendar_years"].contains(draft.unit) }
    private var allCategories: [String] {
        var seen = Set<String>(), out: [String] = []
        for c in aircraftStore.knownCategories + draft.categories where seen.insert(c.lowercased()).inserted { out.append(c) }
        return out
    }

    private static func unitLabel(_ u: String) -> String {
        switch u {
        case "days": String(localized: "Jours")
        case "calendar_months": String(localized: "Mois calendaires")
        case "calendar_years": String(localized: "Années calendaires")
        case "since": String(localized: "Depuis une date")
        default: String(localized: "Depuis toujours")
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom de la règle", text: $draft.name).accessibilityIdentifier("currency-name")
                }
                Section {
                    Picker("Métrique", selection: $draft.metric) {
                        ForEach(CurrencyDraft.metrics, id: \.self) { Text(CurrencyLabels.metric($0)).tag($0) }
                    }
                    comparisonAndTarget(comparison: $draft.comparison, target: $draft.target)
                } header: { Text("Condition") } footer: {
                    Text("Pour un temps, la valeur cible est en heures.")
                }
                Section("Période") {
                    Picker("Unité", selection: $draft.unit) {
                        ForEach(CurrencyDraft.units, id: \.self) { Text(Self.unitLabel($0)).tag($0) }
                    }
                    .onChange(of: draft.unit) { _, unit in if unit == "since", draft.since == nil { draft.since = Date() } }
                    if timeBased { Stepper("Durée : \(draft.value)", value: $draft.value, in: 1...9999) }
                    if draft.unit == "since" {
                        DatePicker("Depuis le", selection: Binding(get: { draft.since ?? Date() }, set: { draft.since = $0 }),
                                   displayedComponents: .date).environment(\.locale, .current)
                    }
                }
                Section {
                    ForEach(allCategories, id: \.self) { c in
                        Toggle(c, isOn: Binding(get: { draft.categories.contains { $0.caseInsensitiveCompare(c) == .orderedSame } },
                                                set: { on in
                            draft.categories.removeAll { $0.caseInsensitiveCompare(c) == .orderedSame }
                            if on { draft.categories.append(c) }
                        }))
                    }
                    HStack {
                        TextField("Nouvelle catégorie", text: $newCategory).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Ajouter") {
                            draft.categories = CategoryList.adding(newCategory, to: draft.categories); newCategory = ""
                        }.disabled(newCategory.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: { Text("Catégories d'aéronef") } footer: {
                    Text("Sans catégorie cochée, tous les aéronefs comptent.")
                }
                Section {
                    ForEach($draft.subs) { $sub in
                        VStack(alignment: .leading) {
                            Picker("Métrique", selection: $sub.metric) {
                                ForEach(CurrencyDraft.metrics, id: \.self) { Text(CurrencyLabels.metric($0)).tag($0) }
                            }
                            comparisonAndTarget(comparison: $sub.comparison, target: $sub.target)
                        }
                    }
                    .onDelete { draft.subs.remove(atOffsets: $0) }
                    Button { draft.subs.append(CurrencyDraft.Sub(id: String(Int(Date().timeIntervalSince1970 * 1000) + draft.subs.count))) } label: {
                        Label("Ajouter une condition liée", systemImage: "plus.circle")
                    }
                } header: { Text("Conditions liées") } footer: {
                    Text("Elles ne comptent que les vols où la métrique principale est supérieure à 0.")
                }
                if showIssues, !draft.validate().isEmpty {
                    Section("À corriger") {
                        ForEach(draft.validate(), id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { hasChanges ? (confirmDiscard = true) : dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Enregistrer") { Task { await save() } }.bold() }
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Abandonner", role: .destructive) { dismiss() }
            }
            .alert("Enregistrement impossible", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
            .task { if !aircraftStore.hasLoaded { await aircraftStore.load() } }
        }
    }

    private func comparisonAndTarget(comparison: Binding<String>, target: Binding<Int>) -> some View {
        HStack {
            Picker("Comparaison", selection: comparison) {
                ForEach(CurrencyDraft.comparisons, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden().fixedSize()
            Spacer()
            Text("Valeur cible")
            Stepper(value: target, in: 0...100_000) { Text("\(target.wrappedValue)").monospacedDigit() }.fixedSize()
        }
    }

    private func save() async {
        guard draft.validate().isEmpty else { showIssues = true; return }
        saving = true; defer { saving = false }
        do { try await validity.save(currency: draft); dismiss() }
        catch { errorMessage = error.localizedDescription }
    }
}

import SwiftUI

/// Édition d'une liste de catégories : ajout libre (Entrée) ou par suggestion, suppression par balayage
private struct CategoryEditor: View {
    @Binding var categories: [String]
    let suggestions: [String]
    @State private var newName = ""

    var body: some View {
        ForEach(categories, id: \.self) { name in Text(name) }
            .onDelete { categories.remove(atOffsets: $0) }
        HStack {
            TextField("Nouvelle catégorie", text: $newName)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .onSubmit(add)
            Button("Ajouter", action: add).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        let free = suggestions.filter { s in !categories.contains { $0.caseInsensitiveCompare(s) == .orderedSame } }
        if !free.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(free, id: \.self) { s in
                        Button(s) { categories = CategoryList.adding(s, to: categories) }
                            .buttonStyle(.bordered).controlSize(.small).buttonBorderShape(.capsule)
                    }
                }
            }
        }
    }

    private func add() {
        categories = CategoryList.adding(newName, to: categories)
        newName = ""
    }
}

struct EditAircraftSheet: View {
    let aircraft: AircraftRecord
    @Environment(\.dismiss) private var dismiss
    @Environment(AircraftStore.self) private var aircraftStore
    @Environment(ValidityStore.self) private var validity
    @State private var custom: [String]
    @State private var saving = false
    @State private var errorMessage: String?

    init(aircraft: AircraftRecord) {
        self.aircraft = aircraft
        _custom = State(initialValue: CategoryList.split(aircraft.customCategory))
    }

    private var changed: Bool { CategoryList.join(custom) != CategoryList.join(CategoryList.split(aircraft.customCategory)) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Immatriculation", value: aircraft.reg)
                    LabeledContent("Type", value: aircraft.model)
                    LabeledContent("Catégories du type", value: CategoryList.split(aircraft.modelCategory).joined(separator: ", ").isEmpty
                                   ? "—" : CategoryList.split(aircraft.modelCategory).joined(separator: ", "))
                } footer: {
                    Text("Le type d'un aéronef ne se change pas ici : cela réécrirait tous ses vols.")
                }
                Section {
                    CategoryEditor(categories: $custom, suggestions: aircraftStore.knownCategories)
                } header: { Text("Catégories propres à cet aéronef") } footer: {
                    Text("S'ajoutent à celles du type. Balayez une ligne pour la retirer.")
                }
            }
            .navigationTitle(aircraft.reg)
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Enregistrer") { Task { await save() } }.bold().disabled(!changed) }
                }
            }
            .alert("Enregistrement impossible", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save() async {
        saving = true; defer { saving = false }
        do {
            try await aircraftStore.saveCustomCategories(of: aircraft, custom)
            await validity.load()          // les filtres de currency et de statistiques utilisent ces catégories
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

struct EditTypeSheet: View {
    let type: AircraftType
    @Environment(\.dismiss) private var dismiss
    @Environment(AircraftStore.self) private var aircraftStore
    @Environment(ValidityStore.self) private var validity
    @State private var draft: AircraftType
    @State private var saving = false
    @State private var errorMessage: String?

    init(type: AircraftType) {
        self.type = type
        _draft = State(initialValue: type)
    }

    private var categories: Binding<[String]> {
        Binding(get: { draft.categories }, set: { draft.category = CategoryList.join($0) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CategoryEditor(categories: categories, suggestions: aircraftStore.knownCategories)
                } header: { Text("Catégories du type \(type.model)") } footer: {
                    Text("Valables pour tous les aéronefs de ce type.")
                }
                Section {
                    Toggle("Monomoteur", isOn: $draft.autoFill.se)
                    Toggle("Multimoteur", isOn: $draft.autoFill.me)
                    Toggle("MCC", isOn: $draft.autoFill.mcc)
                    Toggle("IFR", isOn: $draft.autoFill.ifr)
                    Toggle("Commandant de bord", isOn: $draft.autoFill.pic)
                    Toggle("Co-pilote", isOn: $draft.autoFill.coPilot)
                    Toggle("Double commande", isOn: $draft.autoFill.dual)
                    Toggle("Instructeur", isOn: $draft.autoFill.instructor)
                } header: { Text("Temps remplis automatiquement") } footer: {
                    Text("Réglage utilisé par l'interface web : ces temps reprennent la durée du vol.")
                }
            }
            .navigationTitle(type.model)
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Enregistrer") { Task { await save() } }.bold().disabled(draft == type) }
                }
            }
            .alert("Enregistrement impossible", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func save() async {
        saving = true; defer { saving = false }
        do {
            try await aircraftStore.save(type: draft)
            await validity.load()
            dismiss()
        } catch { errorMessage = error.localizedDescription }
    }
}

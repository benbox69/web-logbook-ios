import SwiftUI

/// Feuille de réglage des filtres de la page Statistiques
struct StatsFilterSheet: View {
    @Binding var filter: StatsFilter
    let flights: [Flight]
    let aircrafts: [AircraftRecord]
    let period: StatsPeriod
    let reference: Date          // date depuis laquelle la période est vue

    @Environment(\.dismiss) private var dismiss
    private let options: StatsFilterOptions
    private let categories: [String: Set<String>]

    init(filter: Binding<StatsFilter>, flights: [Flight], aircrafts: [AircraftRecord], period: StatsPeriod, reference: Date) {
        _filter = filter
        self.flights = flights; self.aircrafts = aircrafts; self.period = period; self.reference = reference
        options = StatsFilterOptions(flights: flights, aircrafts: aircrafts)
        categories = StatsFilter.categoryMap(from: aircrafts)
    }

    /// Nombre de vols retenus avec les filtres actuels (et la période)
    private var matchingCount: Int {
        Statistics.select(flights: flights, period: period, now: reference, filter: filter, categories: categories).count
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type de vol", selection: $filter.kind) {
                        ForEach(StatsFilter.Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Aéronef") {
                    MultiSelectLink(title: "Immatriculation", options: options.registrations, selection: $filter.registrations)
                    MultiSelectLink(title: "Type", options: options.models, selection: $filter.models)
                    if !options.categories.isEmpty {
                        MultiSelectLink(title: "Catégorie", options: options.categories, selection: $filter.categories)
                    }
                }

                Section("Vols") {
                    MultiSelectLink(title: "Aéroport", options: options.airports, selection: $filter.airports)
                    if !options.tags.isEmpty {
                        MultiSelectLink(title: "Tag", options: options.tags, selection: $filter.tags)
                    }
                    MultiSelectLink(title: "Commandant de bord", options: options.picNames, selection: $filter.picNames)
                }

                Section("Contenu du vol") {
                    Toggle("Avec temps de nuit", isOn: $filter.withNight)
                    Toggle("Avec IFR", isOn: $filter.withIFR)
                    Toggle("En double commande", isOn: $filter.withDual)
                }

                Section {
                    Label("\(matchingCount) vols correspondent",
                          systemImage: matchingCount == 0 ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(matchingCount == 0 ? .orange : .secondary)
                }
            }
            .navigationTitle("Filtres")
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Réinitialiser") { filter = StatsFilter(dateRange: filter.dateRange) }.disabled(filter.criteriaCount == 0)
                }
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() }.bold() }
            }
        }
    }
}

/// Ligne « critère › valeurs choisies » qui ouvre une liste à choix multiples
private struct MultiSelectLink: View {
    let title: LocalizedStringKey
    let options: [StatsFilterOptions.Option]
    @Binding var selection: Set<String>

    private var summary: String {
        switch selection.count {
        case 0: return options.isEmpty ? String(localized: "Aucun") : String(localized: "Tous")
        case 1: return selection.first ?? ""
        default: return String(localized: "\(selection.count) choisis")
        }
    }

    var body: some View {
        NavigationLink {
            MultiSelectList(title: title, options: options, selection: $selection)
        } label: {
            LabeledContent(title, value: summary)
        }
        .disabled(options.isEmpty)
    }
}

private struct MultiSelectList: View {
    let title: LocalizedStringKey
    let options: [StatsFilterOptions.Option]
    @Binding var selection: Set<String>
    @State private var search = ""

    private var shown: [StatsFilterOptions.Option] {
        search.isEmpty ? options : options.filter { $0.value.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List {
            ForEach(shown) { option in
                Button {
                    if selection.contains(option.value) { selection.remove(option.value) } else { selection.insert(option.value) }
                } label: {
                    HStack {
                        Text(option.value).foregroundStyle(.primary)
                        Spacer()
                        Text("\(option.count)").foregroundStyle(.secondary).monospacedDigit()
                        Image(systemName: "checkmark").opacity(selection.contains(option.value) ? 1 : 0)
                            .foregroundStyle(.tint)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
        .themedPage()
        .searchable(text: $search, prompt: "Rechercher")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Tout effacer") { selection = [] }.disabled(selection.isEmpty)
            }
        }
        .overlay { if shown.isEmpty { ContentUnavailableView.search(text: search) } }
    }
}

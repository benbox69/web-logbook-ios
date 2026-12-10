import SwiftUI

/// Feuille de réglage des filtres de la page Statistiques
struct StatsFilterSheet: View {
    @Binding var filter: StatsFilter
    let flights: [Flight]
    let aircrafts: [AircraftRecord]
    let period: StatsPeriod

    @Environment(\.dismiss) private var dismiss
    private let options: StatsFilterOptions
    private let categories: [String: Set<String>]

    init(filter: Binding<StatsFilter>, flights: [Flight], aircrafts: [AircraftRecord], period: StatsPeriod) {
        _filter = filter
        self.flights = flights; self.aircrafts = aircrafts; self.period = period
        options = StatsFilterOptions(flights: flights, aircrafts: aircrafts)
        categories = StatsFilter.categoryMap(from: aircrafts)
    }

    /// Nombre de vols retenus avec les filtres actuels (et la période)
    private var matchingCount: Int {
        Statistics.compute(flights: flights, period: period, filter: filter, categories: categories).flightCount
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
                    Toggle("Période personnalisée", isOn: customRangeOn)
                    if let range = filter.dateRange {
                        DatePicker("Du", selection: startBinding(range), displayedComponents: .date)
                        DatePicker("Au", selection: endBinding(range), displayedComponents: .date)
                    }
                } header: {
                    Text("Dates")
                } footer: {
                    Text(filter.dateRange == nil ? "Sinon, la période choisie en haut de la page s'applique."
                                                  : "Remplace la période choisie en haut de la page.")
                }

                Section {
                    Label("\(matchingCount) vols correspondent",
                          systemImage: matchingCount == 0 ? "exclamationmark.circle" : "checkmark.circle")
                        .foregroundStyle(matchingCount == 0 ? .orange : .secondary)
                }
            }
            .navigationTitle("Filtres")
            .navigationBarTitleDisplayMode(.inline)
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Réinitialiser") { filter = StatsFilter() }.disabled(!filter.isActive)
                }
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() }.bold() }
            }
        }
    }

    // MARK: - Période personnalisée

    private var customRangeOn: Binding<Bool> {
        Binding(
            get: { filter.dateRange != nil },
            set: { on in
                guard on else { filter.dateRange = nil; return }
                // par défaut : de la date du plus ancien vol à celle du plus récent
                let dates = flights.compactMap(\.dateValue)
                let end = dates.max() ?? Date()
                let start = dates.min() ?? Calendar(identifier: .gregorian).date(byAdding: .year, value: -1, to: end) ?? end
                filter.dateRange = start...end
            })
    }

    private func startBinding(_ range: ClosedRange<Date>) -> Binding<Date> {
        Binding(get: { range.lowerBound },
                set: { filter.dateRange = $0...max($0, range.upperBound) })
    }
    private func endBinding(_ range: ClosedRange<Date>) -> Binding<Date> {
        Binding(get: { range.upperBound },
                set: { filter.dateRange = min($0, range.lowerBound)...$0 })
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

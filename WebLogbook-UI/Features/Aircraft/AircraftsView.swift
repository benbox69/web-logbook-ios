import SwiftUI

/// Destinations de la page Aéronefs. Navigation uniquement par VALEURS, avec toutes les destinations déclarées à la
/// racine de la pile (`aircraftDestinations()`) : mélanger liens « à destination » et « à valeur » dans une pile pilotée
/// par un chemin empile des pages en double.
enum AircraftRoute: Hashable {
    case list                   // la liste elle-même
    case aircraft(String)       // immatriculation
    case type(String)           // type d'aéronef
}

/// Un vol ouvert depuis la page Aéronefs
struct FlightRoute: Hashable { let id: String }

extension View {
    /// À appliquer UNE fois, à la racine de chaque pile de navigation qui mène aux aéronefs
    func aircraftDestinations() -> some View {
        navigationDestination(for: AircraftRoute.self) { route in
            switch route {
            case .list: AircraftsView()
            case .aircraft(let reg): AircraftDetailView(reg: reg)
            case .type(let model): AircraftTypeDetailView(model: model)
            }
        }
        .navigationDestination(for: FlightRoute.self) { FlightDetailView(flightID: $0.id) }
    }
}

struct AircraftsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(AircraftStore.self) private var aircraftStore

    private enum Sort: String, CaseIterable, Identifiable {
        case hours = "Heures", registration = "Immat.", lastFlight = "Dernier vol"
        var id: String { rawValue }
        var label: String {
            switch self { case .hours: String(localized: "Heures"); case .registration: String(localized: "Immat."); case .lastFlight: String(localized: "Dernier vol") }
        }
    }
    @State private var sort: Sort = .hours
    private enum Page: Hashable { case aircraft, types }
    @State private var page: Page = .aircraft

    /// Sur Mac, la place permet d'afficher les aéronefs et leurs types ensemble
    #if os(macOS)
    private let showsAircraft = true, showsTypes = true
    #else
    private var showsAircraft: Bool { page == .aircraft }
    private var showsTypes: Bool { page == .types }
    #endif

    private func sorted(_ list: [AircraftRecord], usage: [String: AircraftUsage]) -> [AircraftRecord] {
        switch sort {
        case .registration: return list.sorted { $0.reg < $1.reg }
        case .hours: return list.sorted { (usage[$0.reg]?.minutes ?? 0) != (usage[$1.reg]?.minutes ?? 0)
                                          ? (usage[$0.reg]?.minutes ?? 0) > (usage[$1.reg]?.minutes ?? 0) : $0.reg < $1.reg }
        case .lastFlight:
            return list.sorted { a, b in
                let da = usage[a.reg]?.last ?? .distantPast, db = usage[b.reg]?.last ?? .distantPast
                return da != db ? da > db : a.reg < b.reg
            }
        }
    }

    var body: some View {
        let usage = AircraftUsage.byRegistration(store.flights)
        PageList {
            if let date = aircraftStore.cachedAt { Section { OfflineBanner(date: date) } }
            #if !os(macOS)
            Section {
                Picker("Page", selection: $page) {
                    Text("Aéronefs").tag(Page.aircraft)
                    Text("Types").tag(Page.types)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("aircraft-page")
            }
            #endif
            if showsAircraft {
                if !aircraftStore.aircrafts.isEmpty {
                    Section {
                        Picker("Tri", selection: $sort) { ForEach(Sort.allCases) { Text($0.label).tag($0) } }
                            .pickerStyle(.segmented)
                            .desktopLabelsHidden().desktopMaxWidth(300)
                    }
                    .desktopSection(.bare)
                    Section("Aéronefs (\(aircraftStore.aircrafts.count))") {
                        ForEach(sorted(aircraftStore.aircrafts, usage: usage)) { a in
                            NavigationLink(value: AircraftRoute.aircraft(a.reg)) { AircraftRow(aircraft: a, usage: usage[a.reg]) }.desktopRowLink()
                        }
                    }
                    .desktopSection(.tiles)
                }
            }
            if showsTypes {
                if let message = aircraftStore.typesError {
                    Section { Label("Types et catégories indisponibles : \(message)", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.footnote) }
                }
                if !aircraftStore.types.isEmpty {
                    Section {
                        ForEach(aircraftStore.types) { t in
                            NavigationLink(value: AircraftRoute.type(t.model)) { TypeRow(type: t) }.desktopRowLink()
                        }
                    } header: { Text("Types et catégories") } footer: {
                        Text("Les catégories servent aux filtres de currency et de statistiques.")
                    }
                    .desktopSection(.tiles)
                } else if aircraftStore.hasLoaded, aircraftStore.typesError == nil {
                    Section { Text("Aucun type").foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Aéronefs")
        .themedPage()
        .refreshable { await aircraftStore.load(); await store.load() }
        .task { if !aircraftStore.hasLoaded { await aircraftStore.load() } }
        .overlay {
            if !aircraftStore.hasLoaded {
                if aircraftStore.isLoading { ProgressView("Chargement…") }
                else if let message = aircraftStore.errorMessage {
                    ContentUnavailableView {
                        Label("Impossible de charger les aéronefs", systemImage: "wifi.exclamationmark")
                    } description: { Text(message) } actions: {
                        Button("Réessayer") { Task { await aircraftStore.load() } }
                    }
                }
            } else if page == .aircraft, aircraftStore.aircrafts.isEmpty {
                ContentUnavailableView("Aucun aéronef", systemImage: "airplane",
                                       description: Text("Les aéronefs apparaissent avec vos vols."))
            }
        }
    }
}

private struct AircraftRow: View {
    let aircraft: AircraftRecord
    let usage: AircraftUsage?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(aircraft.reg).font(.headline)
                Text([aircraft.model, CategoryList.split(aircraft.category).joined(separator: ", ")]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Duration.display(usage?.minutes ?? 0)).monospacedDigit()
                Text("\(usage?.flights ?? 0) vols").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct TypeRow: View {
    let type: AircraftType

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(type.model).font(.headline)
            Text(type.categories.isEmpty ? String(localized: "Aucune catégorie") : type.categories.joined(separator: ", "))
                .font(.caption).foregroundStyle(.secondary)
            if type.autoFill.any {
                Text("Remplit : \(type.autoFill.labels.joined(separator: ", "))").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}

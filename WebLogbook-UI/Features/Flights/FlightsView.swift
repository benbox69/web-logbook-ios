import SwiftUI

struct FlightsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session

    @State private var search = ""
    @State private var path: [String] = []   // uuid des vols ouverts
    @State private var formRequest: FormRequest?

    private struct MonthSection: Identifiable {
        let id: String
        let title: String
        var flights: [Flight]
    }

    /// Vols filtrés par la recherche : tous les mots doivent être présents
    private var filtered: [Flight] {
        let words = search.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return store.flights }
        return store.flights.filter { f in words.allSatisfy { f.searchText.contains($0) } }
    }

    /// Regroupement par mois (l'ordre du serveur, du plus récent au plus ancien, est conservé)
    private var sections: [MonthSection] {
        var result: [MonthSection] = []
        for flight in filtered {
            let date = flight.dateValue
            let key = date.map { Calendar(identifier: .gregorian).dateComponents([.year, .month], from: $0) }
                .map { "\($0.year ?? 0)-\($0.month ?? 0)" } ?? "?"
            if result.last?.id == key {
                result[result.count - 1].flights.append(flight)
            } else {
                result.append(MonthSection(id: key, title: date?.monthText.firstUppercased ?? String(localized: "Date inconnue"), flights: [flight]))
            }
        }
        return result
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let date = store.cachedAt {
                    Section { OfflineBanner(date: date) }
                }
                if session.compatibilityMessage != nil {
                    Section { CompatibilityBanner() }
                }
                if let message = store.errorMessage, store.hasLoaded {
                    Section { Label(message, systemImage: "wifi.exclamationmark").foregroundStyle(.orange) }
                }
                if search.isEmpty && store.hasLoaded && !store.flights.isEmpty {
                    Section { SummaryCard() }.listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.flights) { flight in
                            NavigationLink(value: flight.uuid) { FlightRow(flight: flight) }
                        }
                    }
                }
            }
            .navigationTitle("Mes vols")
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        formRequest = FormRequest(
                            title: "Nouveau vol",
                            draft: .new())
                    } label: { Image(systemName: "plus") }
                    .disabled(!session.canWrite || store.isOffline)
                    .accessibilityLabel("Nouveau vol")
                }
            }
            .sheet(item: $formRequest) { FlightFormView(title: $0.title, draft: $0.draft) }
            .navigationDestination(for: String.self) { FlightDetailView(flightID: $0) }
            .searchable(text: $search, prompt: "Aéroport, immat., remarque…")
            .refreshable {
                await store.load()
                if !session.canWrite { await session.refreshServerInfo() }   // version relue (ex. retour du réseau)
            }
            .overlay { overlayContent }
        }
        .task {
            if !store.hasLoaded { await store.load() }
        }
    }

    @ViewBuilder private var overlayContent: some View {
        if !store.hasLoaded {
            if store.isLoading {
                ProgressView("Chargement des vols…")
            } else if let message = store.errorMessage {
                ContentUnavailableView {
                    Label("Impossible de charger les vols", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Réessayer") { Task { await store.load() } }
                }
            }
        } else if store.flights.isEmpty {
            ContentUnavailableView("Aucun vol", systemImage: "airplane",
                                   description: Text("Le logbook est vide."))
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }
}

struct SummaryCard: View {
    @Environment(FlightStore.self) private var store

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "airplane.circle.fill")
                .font(.system(size: 38))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Heures de vol totales").font(.subheadline).foregroundStyle(.secondary)
                Text(Duration.display(store.totalMinutes)).font(.title.bold())
                Text([String(localized: "\(Duration.display(store.thisMonthMinutes)) ce mois-ci"), String(localized: "\(store.flights.count) vols"), String(localized: "\(store.landings) atterrissages")].joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
        .cardBackground()
        .padding(.vertical, 4)
    }
}

struct FlightRow: View {
    let flight: Flight

    // Mac : l'écran est grand et le texte système y est plus petit que sur iPhone
    #if os(macOS)
    private let routeFont = Font.system(size: 15, weight: .semibold)
    private let dateFont = Font.system(size: 13)
    private let detailFont = Font.system(size: 12)
    private let durationFont = Font.system(size: 15, weight: .medium)
    #else
    private let routeFont = Font.headline
    private let dateFont = Font.caption
    private let detailFont = Font.caption
    private let durationFont = Font.body
    #endif

    var body: some View {
        HStack {
            Image(systemName: flight.isSimulator ? "gauge.with.dots.needle.67percent" : "airplane").foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(flight.route).font(routeFont)
                Text(flight.dateValue?.shortText ?? flight.date).font(dateFont)
                if !flight.aircraft.model.isEmpty || !flight.aircraft.reg.isEmpty {
                    Text("\(flight.aircraft.model) (\(flight.aircraft.reg))")
                        .font(detailFont).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Duration.display(flight.totalMinutes)).font(durationFont).monospacedDigit()
                if flight.nightMinutes > 0 || flight.landings.night > 0 {
                    Image(systemName: "moon.fill").font(.caption).foregroundStyle(.indigo)
                }
            }
        }
        .padding(.vertical, 2)
        #if os(macOS)
        .padding(.vertical, 3)
        #endif
    }
}

#if os(macOS)
import SwiftUI

/// Écran « Mes vols » pour Mac : la liste des vols par mois à gauche, le vol choisi et ses données à droite.
struct FlightsMacView: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session

    @State private var search = ""
    @State private var selectedID: String?
    @State private var formRequest: FormRequest?
    @FocusState private var searchFocused: Bool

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
        NavigationStack {
            HSplitView {
                listPane
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 380, maxHeight: .infinity)
                detailPane
                    .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
            }
            .navigationTitle("Mes vols")
            .toolbar {
                ToolbarItemGroup {
                    Button { Task { await store.load() } } label: { Label("Actualiser", systemImage: "arrow.clockwise") }
                        .keyboardShortcut("r").help("Actualiser")
                    Button { formRequest = FormRequest(title: "Nouveau vol", draft: .new()) } label: { Label("Nouveau vol", systemImage: "plus") }
                        .keyboardShortcut("n").help("Nouveau vol")
                        .disabled(!session.canWrite || store.isOffline)
                }
            }
            .sheet(item: $formRequest) { FlightFormView(title: $0.title, draft: $0.draft) }
        }
        .task { if !store.hasLoaded { await store.load() } }
        // le vol le plus récent est affiché d'office (à l'ouverture, ou quand le vol choisi vient d'être supprimé)
        .onChange(of: store.revision, initial: true) { _, _ in
            if selectedID.flatMap({ store.flight(id: $0) }) == nil { selectedID = store.flights.first?.uuid }
        }
    }

    // MARK: - Liste

    private var listPane: some View {
        VStack(spacing: 0) {
            searchField
            List(selection: $selectedID) {
                if let date = store.cachedAt { Section { OfflineBanner(date: date) } }
                if session.compatibilityMessage != nil { Section { CompatibilityBanner() } }
                if search.isEmpty && store.hasLoaded && !store.flights.isEmpty {
                    Section { SummaryCard() }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                ForEach(sections) { section in
                    Section(section.title) {
                        ForEach(section.flights) { FlightRow(flight: $0).tag($0.uuid) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 38)
            .overlay { emptyState }
        }
        .background(Theme.background)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Aéroport, immat., remarque…", text: $search)
                .textFieldStyle(.plain)
                .focused($searchFocused)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Button("") { searchFocused = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true))
    }

    @ViewBuilder private var emptyState: some View {
        if !store.hasLoaded {
            if store.isLoading {
                ProgressView("Chargement des vols…")
            } else if let message = store.errorMessage {
                ContentUnavailableView {
                    Label("Impossible de charger les vols", systemImage: "wifi.exclamationmark")
                } description: { Text(message) } actions: {
                    Button("Réessayer") { Task { await store.load() } }
                }
            }
        } else if store.flights.isEmpty {
            ContentUnavailableView("Aucun vol", systemImage: "airplane", description: Text("Le logbook est vide."))
        } else if filtered.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }

    // MARK: - Détail

    @ViewBuilder private var detailPane: some View {
        if let id = selectedID, store.flight(id: id) != nil {
            FlightDetailView(flightID: id, embedded: true, onMove: { selectedID = $0 }).id(id)
        } else {
            ContentUnavailableView("Aucun vol sélectionné", systemImage: "airplane",
                                   description: Text("Choisissez un vol dans la liste."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
        }
    }
}
#endif

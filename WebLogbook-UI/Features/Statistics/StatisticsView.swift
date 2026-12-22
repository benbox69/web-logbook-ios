import SwiftUI

/// Vols de la sélection, ouverts depuis la page Statistiques
private struct StatsFlightsRoute: Hashable { let ids: [String] }

/// Statistiques : une période (avec retour en arrière), des filtres, une grandeur au choix, puis le détail et les classements
struct StatisticsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(ValidityStore.self) private var validity
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var window = StatsWindow()
    @State private var filter = StatsFilter()
    @State private var metric: StatsMetric = .hours
    @State private var showFilters = false

    var body: some View {
        NavigationStack {
            let now = Date()
            let categories = StatsFilter.categoryMap(from: validity.aircrafts)
            let reference = window.reference(now: now)
            let flights = Statistics.select(flights: store.flights, period: window.period, now: reference, filter: filter, categories: categories)
            let s = Statistics.compute(flights: store.flights, period: window.period, now: reference, filter: filter, categories: categories)
            ScrollView {
                VStack(spacing: 14) {
                    StatsPeriodBar(window: $window, customRange: $filter.dateRange, dates: store.flights.compactMap(\.dateValue), now: now)
                    StatsFilterBar(filter: $filter, options: StatsFilterOptions(flights: store.flights, aircrafts: validity.aircrafts))

                    if flights.isEmpty {
                        ContentUnavailableView {
                            Label(filter.criteriaCount > 0 ? "Aucun vol ne correspond aux filtres" : "Aucun vol sur cette période",
                                  systemImage: "chart.bar")
                        } actions: {
                            if filter.criteriaCount > 0 { Button("Réinitialiser les filtres") { filter = StatsFilter(dateRange: filter.dateRange) } }
                        }
                        .padding(.top, 40)
                    } else {
                        StatsTiles(totals: s.totals, previous: previousTotals(now: now, categories: categories), metric: $metric,
                                   caption: comparisonCaption(now: now))
                        StatsChartCard(stats: s, previous: previousSeries(now: now, categories: categories), metric: metric,
                                       axis: filter.dateRange == nil ? window.axis(now: now) : nil, names: seriesNames(now: now),
                                       openMonth: openMonth)
                        if sizeClass != .compact {
                            HStack(alignment: .top, spacing: 14) {
                                StatsDetailCard(stats: s)
                                StatsRankingCard(flights: flights, metric: metric, filter: $filter)
                            }
                        } else {
                            StatsRankingCard(flights: flights, metric: metric, filter: $filter)
                            StatsDetailCard(stats: s)
                        }
                        NavigationLink(value: StatsFlightsRoute(ids: flights.map(\.uuid))) {
                            HStack {
                                Label("Voir les vols de la sélection", systemImage: "list.bullet")
                                Spacer()
                                Text("\(flights.count)").foregroundStyle(.secondary).monospacedDigit()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }
                            .padding()
                            .cardBackground()
                        }
                    }
                }
                .padding()
                .desktopPlainControls()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Statistiques")
            .aircraftDestinations()
            .navigationDestination(for: StatsFlightsRoute.self) { StatsFlightsList(ids: $0.ids) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Image(systemName: filter.criteriaCount > 0 ? "line.3.horizontal.decrease.circle.fill"
                                                          : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(filter.criteriaCount > 0 ? "Filtres (\(filter.criteriaCount) actifs)" : "Filtres")
                }
            }
            .sheet(isPresented: $showFilters) {
                StatsFilterSheet(filter: $filter, flights: store.flights, aircrafts: validity.aircrafts, period: window.period, reference: reference)
                    .presentationDetents([.large])
            }
        }
    }

    // MARK: - Comparaison avec la période précédente

    private func previousTotals(now: Date, categories: [String: Set<String>]) -> StatsTotals? {
        let cal = StatsWindow.calendar
        // dates libres : les mêmes dates, un an avant
        let custom = filter.dateRange.flatMap { r -> ClosedRange<Date>? in
            guard let from = cal.date(byAdding: .year, value: -1, to: r.lowerBound), let to = cal.date(byAdding: .year, value: -1, to: r.upperBound) else { return nil }
            return from...max(from, to)
        }
        guard let range = filter.dateRange == nil ? window.previousRange(now: now) : custom else { return nil }
        var f = filter; f.dateRange = range
        var t = StatsTotals()
        for flight in Statistics.select(flights: store.flights, period: .all, filter: f, categories: categories) { t.add(flight) }
        return t.flights > 0 ? t : nil
    }

    /// Série de la période précédente, entière, ramenée aux dates de la période affichée
    private func previousSeries(now: Date, categories: [String: Set<String>]) -> [Statistics.Bucket] {
        guard filter.dateRange == nil, window.period != .all else { return [] }
        var w = window; w.offset -= 1
        // le mois ou l'année précédents sont pris en entier, même si la période affichée est en cours
        let s = Statistics.compute(flights: store.flights, period: w.period, now: w.reference(now: now), filter: filter, categories: categories)
        guard s.flightCount > 0 else { return [] }
        let cal = StatsWindow.calendar, unit: Calendar.Component = window.period == .thisMonth ? .month : .year
        return s.series.compactMap { b in
            guard let d = cal.date(byAdding: unit, value: 1, to: b.date),
                  cal.component(.day, from: d) == cal.component(.day, from: b.date) else { return nil }   // pas de 31 dans le mois affiché
            return Statistics.Bucket(date: d, totals: b.totals)
        }
    }

    private func seriesNames(now: Date) -> (current: String, previous: String) {
        guard filter.dateRange == nil, window.period != .all else { return ("", "") }
        var w = window; w.offset -= 1
        return (window.title(now: now), w.title(now: now))
    }

    private func comparisonCaption(now: Date) -> String {
        if filter.dateRange != nil { return String(localized: "Par rapport aux mêmes dates, un an avant") }
        let name = seriesNames(now: now).previous
        return window.offset == 0 && window.period != .last12
            ? String(localized: "Par rapport à \(name), à la même date") : String(localized: "Par rapport à \(name)")
    }

    /// Ouvre le mois touché dans le graphique
    private func openMonth(_ date: Date) {
        let cal = StatsWindow.calendar
        let months = cal.dateComponents([.month], from: cal.startOfMonth(for: Date()), to: cal.startOfMonth(for: date)).month ?? 0
        filter.dateRange = nil
        window = StatsWindow(period: .thisMonth, offset: min(0, months))
    }
}

/// Vols de la sélection, du plus récent au plus ancien
private struct StatsFlightsList: View {
    let ids: [String]
    @Environment(FlightStore.self) private var store

    var body: some View {
        let wanted = Set(ids)
        List(store.flights.filter { wanted.contains($0.uuid) }) { flight in
            NavigationLink(value: FlightRoute(id: flight.uuid)) { FlightRow(flight: flight) }
        }
        .themedPage()
        .navigationTitle("Vols de la sélection")
        .navigationBarTitleDisplayMode(.inline)
    }
}

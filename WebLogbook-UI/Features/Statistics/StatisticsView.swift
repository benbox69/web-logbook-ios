import SwiftUI
import Charts

struct StatisticsView: View {
    @Environment(FlightStore.self) private var store
    @Environment(ValidityStore.self) private var validity
    @State private var period: StatsPeriod = .thisYear
    @State private var filter = StatsFilter()
    @State private var showFilters = false

    private var stats: Statistics {
        Statistics.compute(flights: store.flights, period: period, filter: filter,
                           categories: StatsFilter.categoryMap(from: validity.aircrafts))
    }

    private func rangeText(_ r: ClosedRange<Date>) -> String {
        "\(FlightDate.display(r.lowerBound)) → \(FlightDate.display(r.upperBound))"
    }

    var body: some View {
        NavigationStack {
            let s = stats
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Période", selection: $period) {
                        ForEach(StatsPeriod.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(filter.dateRange != nil)       // la période personnalisée du filtre la remplace

                    if filter.isActive { activeFilters }

                    if s.flightCount == 0 {
                        ContentUnavailableView {
                            Label(filter.isActive ? "Aucun vol ne correspond aux filtres" : "Aucun vol sur cette période",
                                  systemImage: "chart.bar")
                        } actions: {
                            if filter.isActive { Button("Réinitialiser les filtres") { filter = StatsFilter() } }
                        }
                        .padding(.top, 40)
                    } else {
                        totalCard(s)
                        chartCard(s)
                        landingsCard(s)
                        if !s.byAircraft.isEmpty { aircraftCard(s) }
                        if !s.byAirport.isEmpty { airportsCard(s) }
                    }
                }
                .padding()
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Statistiques")
            .aircraftDestinations()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showFilters = true } label: {
                        Image(systemName: filter.isActive ? "line.3.horizontal.decrease.circle.fill"
                                                          : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel(filter.isActive ? "Filtres (\(filter.activeCount) actifs)" : "Filtres")
                }
            }
            .sheet(isPresented: $showFilters) {
                StatsFilterSheet(filter: $filter, flights: store.flights, aircrafts: validity.aircrafts, period: period)
                    .presentationDetents([.large])
            }
        }
    }

    /// Pastilles des critères actifs ; un appui sur ✕ retire le critère
    private var activeFilters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filter.summary(dateText: rangeText), id: \.criterion) { item in
                    Button {
                        filter.clear(item.criterion)
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.label).lineLimit(1)
                            Image(systemName: "xmark.circle.fill").imageScale(.small)
                        }
                        .font(.footnote.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.tint.opacity(0.18), in: Capsule())
                        .foregroundStyle(.tint)
                    }
                    .accessibilityLabel("Retirer le filtre \(item.label)")
                }
                if filter.activeCount > 1 {
                    Button("Tout effacer") { filter = StatsFilter() }.font(.footnote)
                }
            }
        }
    }

    // MARK: - Cartes

    private func totalCard(_ s: Statistics) -> some View {
        Card("Temps de vol") {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Duration.display(s.totalMinutes)).font(.largeTitle.bold())
                    Text("\(s.flightCount) vols") + Text(" · ") + Text("moyenne \(Duration.display(s.averageMinutes))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Chart {
                    SectorMark(angle: .value("Jour", s.dayMinutes), innerRadius: .ratio(0.62))
                        .foregroundStyle(.blue)
                    SectorMark(angle: .value("Nuit", s.nightMinutes), innerRadius: .ratio(0.62))
                        .foregroundStyle(.indigo)
                }
                .frame(width: 80, height: 80)
                .opacity(s.totalMinutes > 0 ? 1 : 0.2)
            }
            Divider()
            line("Jour", s.dayMinutes, share: s.totalMinutes, color: .blue)
            line("Nuit", s.nightMinutes, share: s.totalMinutes, color: .indigo)
            if s.ifrMinutes > 0 { line("IFR", s.ifrMinutes, share: s.totalMinutes, color: .teal) }
            if s.picMinutes > 0 { line("Commandant de bord", s.picMinutes, share: s.totalMinutes, color: .orange) }
            if s.dualMinutes > 0 { line("Double commande", s.dualMinutes, share: s.totalMinutes, color: Theme.success) }
            if s.distance > 0 {
                HStack { Text("Distance").foregroundStyle(.secondary); Spacer(); Text("\(Int(s.distance.rounded())) NM") }
                    .font(.subheadline)
            }
        }
    }

    private func line(_ label: LocalizedStringKey, _ minutes: Int, share total: Int, color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(Duration.display(minutes)).monospacedDigit()
            Text(total > 0 ? "\(Int((Double(minutes) / Double(total) * 100).rounded())) %" : "—")
                .foregroundStyle(.secondary).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
        .font(.subheadline)
    }

    private func chartCard(_ s: Statistics) -> some View {
        let unit: Calendar.Component = switch s.granularity { case .day: .day; case .month: .month; case .year: .year }
        let title: LocalizedStringKey = switch s.granularity { case .day: "Heures de vol par jour"; case .month: "Heures de vol par mois"
                                           case .year: "Heures de vol par an" }
        return Card(title) {
            Chart(s.series) { bucket in
                BarMark(x: .value("Date", bucket.date, unit: unit),
                        y: .value("Heures", Double(bucket.minutes) / 60))
                .foregroundStyle(.blue.gradient)
                .cornerRadius(3)
            }
            .chartXAxis {
                switch s.granularity {
                case .day:
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisGridLine(); AxisValueLabel(format: .dateTime.day().locale(.current))
                    }
                case .month:
                    AxisMarks(values: .stride(by: .month)) { _ in
                        AxisValueLabel(format: .dateTime.month(.narrow).locale(.current))
                    }
                case .year:
                    AxisMarks(values: .stride(by: .year)) { _ in
                        AxisValueLabel(format: .dateTime.year(.twoDigits).locale(.current))
                    }
                }
            }
            .chartYAxis { AxisMarks { AxisGridLine(); AxisValueLabel() } }
            .chartYAxisLabel("h", position: .topLeading)
            .frame(height: 170)
        }
    }

    private func landingsCard(_ s: Statistics) -> some View {
        Card("Atterrissages") {
            HStack {
                metric("Jour", "\(s.dayLandings)", icon: "sun.max.fill", color: .orange)
                metric("Nuit", "\(s.nightLandings)", icon: "moon.fill", color: .indigo)
                metric("Total", "\(s.landings)", icon: "arrow.down.to.line", color: .blue)
            }
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String, icon: String, color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title2.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func aircraftCard(_ s: Statistics) -> some View {
        let top = Array(s.byAircraft.prefix(8))
        return Card("Par aéronef") {
            Chart(top) { item in
                BarMark(x: .value("Heures", Double(item.minutes) / 60), y: .value("Aéronef", item.label))
                    .foregroundStyle(.blue.gradient)
                    .annotation(position: .trailing) {
                        Text(Duration.display(item.minutes)).font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis(.hidden)
            .chartYScale(domain: top.map(\.label))
            .frame(height: CGFloat(top.count) * 34 + 8)
            if s.byAircraft.count > top.count {
                Text("+ \(s.byAircraft.count - top.count) autres aéronefs").font(.caption).foregroundStyle(.secondary)
            }
            NavigationLink(value: AircraftRoute.list) {
                Label("Tous les aéronefs", systemImage: "airplane").font(.subheadline)
            }
        }
    }

    private func airportsCard(_ s: Statistics) -> some View {
        Card("Aéroports les plus fréquentés") {
            ForEach(s.byAirport.prefix(8)) { airport in
                HStack {
                    Text(airport.code).font(.subheadline.monospaced())
                    Spacer()
                    Text("\(airport.count) passages").foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
    }
}

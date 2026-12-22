import SwiftUI
import Charts

extension StatsMetric {
    var label: String {
        switch self {
        case .hours: String(localized: "Heures"); case .flights: String(localized: "Vols")
        case .landings: String(localized: "Atterrissages"); case .distance: String(localized: "Distance")
        }
    }
    var icon: String {
        switch self { case .hours: "clock"; case .flights: "airplane"; case .landings: "airplane.arrival"; case .distance: "point.topleft.down.to.point.bottomright.curvepath" }
    }
    func text(_ t: StatsTotals) -> String {
        switch self {
        case .hours: Duration.display(t.minutes)
        case .flights: t.flights.formatted()
        case .landings: t.landings.formatted()
        case .distance: "\(Int(t.distance.rounded()).formatted()) NM"
        }
    }
}

// MARK: - Chiffres clés

/// Quatre chiffres clés ; toucher l'un d'eux choisit la grandeur du graphique et des classements
struct StatsTiles: View {
    let totals: StatsTotals
    let previous: StatsTotals?
    @Binding var metric: StatsMetric
    let caption: String
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: sizeClass != .compact ? 4 : 2), spacing: 10) {
                ForEach(StatsMetric.allCases) { tile($0) }
            }
            if previous != nil { Text(caption).font(.caption).foregroundStyle(.secondary).padding(.leading, 4) }
        }
    }

    private func tile(_ m: StatsMetric) -> some View {
        let selected = m == metric
        return Button { metric = m } label: {
            VStack(alignment: .leading, spacing: 4) {
                Label(m.label, systemImage: m.icon).font(.caption).foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(m.text(totals)).font(.title2.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 0)
                    if let change = change(m) { Text(change).font(.caption.weight(.medium)).monospacedDigit().foregroundStyle(.secondary) }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 14))
            .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.tint, lineWidth: selected ? 2 : 0) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func change(_ m: StatsMetric) -> String? {
        guard let old = previous?.value(m), old > 0 else { return nil }
        let r = (totals.value(m) - old) / old
        guard r <= 3 else { return nil }        // période précédente presque vide : le pourcentage n'apprend rien
        return r.formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false)))
    }
}

// MARK: - Graphique

struct StatsChartCard: View {
    #if os(macOS)
    private static let hint: LocalizedStringKey = "Cliquez sur une barre pour voir sa valeur"
    #else
    private static let hint: LocalizedStringKey = "Touchez une barre pour voir sa valeur"
    #endif

    let stats: Statistics
    let previous: [Statistics.Bucket]
    let metric: StatsMetric
    let axis: ClosedRange<Date>?
    let names: (current: String, previous: String)
    let openMonth: (Date) -> Void

    private enum Mode: Hashable { case simple, dayNight, compare }
    @State private var chosen: Mode = .simple
    @State private var selected: Date?

    private struct Point: Identifiable {
        let date: Date, value: Double, series: String
        var id: String { series + "\(date.timeIntervalSince1970)" }
    }

    private var canSplit: Bool { metric == .hours || metric == .landings }
    private var canCompare: Bool { !previous.isEmpty }
    /// Un mode devenu impossible (autre grandeur, « Tout ») revient à l'affichage simple
    private var mode: Mode {
        switch chosen { case .dayNight where !canSplit: .simple; case .compare where !canCompare: .simple; default: chosen }
    }
    private var unit: Calendar.Component {
        switch stats.granularity { case .day: .day; case .month: .month; case .year: .year }
    }
    private var dayName: String { String(localized: "Jour") }
    private var nightName: String { String(localized: "Nuit") }

    private var points: [Point] {
        switch mode {
        case .simple:
            return stats.series.map { Point(date: $0.date, value: $0.totals.value(metric), series: metric.label) }
        case .dayNight:
            return stats.series.flatMap { b -> [Point] in
                let night = metric == .hours ? Double(b.totals.night) / 60 : Double(b.totals.nightLandings)
                return [Point(date: b.date, value: max(0, b.totals.value(metric) - night), series: dayName),
                        Point(date: b.date, value: night, series: nightName)]
            }
        case .compare:
            return previous.map { Point(date: $0.date, value: $0.totals.value(metric), series: names.previous) }
                + stats.series.map { Point(date: $0.date, value: $0.totals.value(metric), series: names.current) }
        }
    }
    private var colors: KeyValuePairs<String, Color> {
        switch mode {
        case .simple: [metric.label: .accentColor]
        case .dayNight: [dayName: .accentColor, nightName: .orange]
        case .compare: [names.previous: Color.secondary.opacity(0.45), names.current: .accentColor]
        }
    }

    private var title: LocalizedStringKey {
        switch stats.granularity { case .day: "Par jour"; case .month: "Par mois"; case .year: "Par an" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.headline)
                Spacer()
                if canSplit || canCompare {
                    Menu {
                        Picker("Affichage", selection: Binding(get: { mode }, set: { chosen = $0 })) {
                            Text("Simple").tag(Mode.simple)
                            if canSplit { Text("Jour et nuit").tag(Mode.dayNight) }
                            if canCompare { Text("Comparer à \(names.previous)").tag(Mode.compare) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            switch mode {
                            case .simple: Text("Affichage")
                            case .dayNight: Text("Jour et nuit")
                            case .compare: Text("Comparer à \(names.previous)")
                            }
                            Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        }
                        .font(.subheadline)
                    }
                    .accessibilityLabel("Affichage du graphique")
                }
            }
            selectionLine
            chart
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .onChange(of: stats.series.map(\.date)) { selected = nil }
    }

    /// Valeur de la barre touchée, ou l'invitation à en toucher une
    @ViewBuilder private var selectionLine: some View {
        HStack {
            if let bucket = stats.series.first(where: { $0.date == selected }) {
                Text("\(bucketTitle(bucket.date)) : \(metric.text(bucket.totals))").font(.subheadline.weight(.semibold))
                if mode == .compare {
                    let old = previous.first { $0.date == bucket.date }?.totals ?? StatsTotals()
                    Text("contre \(metric.text(old))").font(.subheadline).foregroundStyle(.secondary)
                } else if metric != .flights {
                    Text("\(bucket.totals.flights) vols").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if stats.granularity == .month && bucket.totals.flights > 0 {
                    Button("Ouvrir") { openMonth(bucket.date) }.font(.subheadline)
                }
            } else {
                Text(Self.hint).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }

    private func bucketTitle(_ d: Date) -> String {
        switch stats.granularity {
        case .day: d.formatted(.dateTime.day().month(.abbreviated).locale(.current))
        case .month: d.formatted(.dateTime.month(.abbreviated).year().locale(.current)).firstUppercased
        case .year: d.formatted(.dateTime.year().locale(.current))
        }
    }

    private var chart: some View {
        Chart(points) { p in
            if mode == .compare {
                bar(p).position(by: .value("Série", p.series))
            } else {
                bar(p)
            }
        }
        .chartForegroundStyleScale(colors)
        .chartLegend(mode == .simple ? .hidden : .visible)
        .chartXScale(domain: domain)
        .chartXAxis {
            AxisMarks(values: .stride(by: unit, count: stride)) { _ in
                AxisValueLabel(format: labelFormat, centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(yLabel(d)) } }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle()).onTapGesture { point in
                    guard let frame = proxy.plotFrame, let date = proxy.value(atX: point.x - geo[frame].origin.x, as: Date.self) else { return }
                    let hit = stats.series.last { $0.date <= date }?.date
                    selected = hit == selected ? nil : hit
                }
            }
        }
        .desktopChartHeight()
        .accessibilityIdentifier("stats-chart")
    }

    private func bar(_ p: Point) -> some ChartContent {
        BarMark(x: .value("Date", p.date, unit: unit), y: .value("Valeur", p.value))
            .foregroundStyle(by: .value("Série", p.series))
            .opacity(selected == nil || selected == p.date ? 1 : 0.35)
            .cornerRadius(3)
    }

    private var domain: ClosedRange<Date> {
        if let axis { return axis }
        let cal = StatsWindow.calendar
        guard let first = stats.series.first?.date, let last = stats.series.last?.date,
              let end = cal.date(byAdding: unit, value: 1, to: last) else { return Date.distantPast...Date.distantFuture }
        return first...end
    }
    /// Une étiquette sur `stride` : pas de chevauchement sur les longues séries
    private var stride: Int {
        let n = stats.series.count
        switch stats.granularity {
        case .day: return n > 14 || axis != nil ? 5 : 1
        case .month: return n <= 13 ? 1 : 6
        case .year: return max(1, n / 8 + (n % 8 == 0 ? 0 : 1))
        }
    }
    private var labelFormat: Date.FormatStyle {
        switch stats.granularity {
        case .day: .dateTime.day().locale(.current)
        case .month: stats.series.count <= 13 ? .dateTime.month(.narrow).locale(.current) : .dateTime.month(.abbreviated).year(.twoDigits).locale(.current)
        case .year: .dateTime.year().locale(.current)
        }
    }
    private func yLabel(_ d: Double) -> String {
        let n = d.formatted(.number.precision(.fractionLength(0...1)))
        return metric == .hours ? n + " h" : n
    }
}

// MARK: - Classements

/// Classement par aéronef, type, aéroport… Toucher une ligne filtre toute la page dessus.
struct StatsRankingCard: View {
    let flights: [Flight]
    let metric: StatsMetric
    @Binding var filter: StatsFilter
    @State private var dimension: StatsDimension = .aircraft
    @State private var expanded = false

    private func label(_ d: StatsDimension) -> String {
        switch d {
        case .aircraft: String(localized: "Aéronefs"); case .model: String(localized: "Types")
        case .airport: String(localized: "Aéroports"); case .pic: String(localized: "Commandants de bord"); case .tag: String(localized: "Tags")
        }
    }
    /// Pour un aéroport, seul le nombre de vols a un sens
    private var shown: StatsMetric { dimension == .airport ? .flights : metric }

    private func apply(_ key: String) {
        switch dimension {
        case .aircraft: filter.registrations = [key]
        case .model: filter.models = [key]
        case .airport: filter.airports = [key]
        case .pic: filter.picNames = [key]
        case .tag: filter.tags = [key]
        }
    }
    /// Lignes filtrables : le filtre porte sur l'immatriculation et le type de l'aéronef (pas sur un simulateur ni un vol sans immatriculation)
    private func canFilter(_ key: String) -> Bool {
        switch dimension {
        case .aircraft: flights.contains { $0.aircraft.reg == key }
        case .model: flights.contains { $0.aircraft.model == key }
        default: true
        }
    }

    var body: some View {
        let ranks = Statistics.ranking(flights, by: dimension, metric: shown)
        let top = ranks.first?.totals.value(shown) ?? 0
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Classement").font(.headline)
                Spacer()
                Menu {
                    Picker("Classer par", selection: $dimension) { ForEach(StatsDimension.allCases) { Text(label($0)).tag($0) } }
                } label: {
                    HStack(spacing: 4) { Text(label(dimension)); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }.font(.subheadline)
                }
                .accessibilityLabel("Classer par \(label(dimension))")
            }
            if ranks.isEmpty { Text("Aucune donnée").font(.subheadline).foregroundStyle(.secondary) }
            ForEach(expanded ? ranks : Array(ranks.prefix(5))) { r in
                Button { apply(r.key) } label: { row(r, top: top) }
                    .buttonStyle(.plain)
                    .disabled(!canFilter(r.key))
                    .accessibilityHint("Filtre la page")
            }
            if ranks.count > 5 {
                Button(expanded ? "Réduire" : "Tout afficher (\(ranks.count))") { withAnimation { expanded.toggle() } }.font(.subheadline)
            }
            if dimension == .aircraft {
                NavigationLink(value: AircraftRoute.list) { Label("Tous les aéronefs", systemImage: "airplane").font(.subheadline) }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground()
        .onChange(of: dimension) { expanded = false }
    }

    private func row(_ r: Statistics.Rank, top: Double) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(r.key).lineLimit(1)
                Spacer()
                if shown != .flights { Text("\(r.totals.flights) vols").font(.caption).foregroundStyle(.secondary) }
                Text(shown == .flights ? String(localized: "\(r.totals.flights) vols") : shown.text(r.totals)).monospacedDigit().fontWeight(.medium)
            }
            .font(.subheadline)
            StatsBar(fraction: top > 0 ? r.totals.value(shown) / top : 0)
        }
        .contentShape(Rectangle())
    }
}

private struct StatsBar: View {
    let fraction: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.15))
                Capsule().fill(.tint).frame(width: fraction > 0 ? max(4, geo.size.width * min(1, fraction)) : 0)
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

// MARK: - Détail des heures

/// Heures par fonction et par condition, en part du total ; seules les lignes non nulles s'affichent
struct StatsDetailCard: View {
    let stats: Statistics

    private var lines: [(LocalizedStringKey, Int)] {
        [("Commandant de bord", stats.picMinutes), ("Copilote", stats.coPilotMinutes), ("Double commande", stats.dualMinutes),
         ("Instructeur", stats.instructorMinutes), ("Nuit", stats.nightMinutes), ("IFR", stats.ifrMinutes),
         ("Navigation", stats.crossCountryMinutes), ("Monomoteur", stats.singleEngineMinutes), ("Multimoteur", stats.multiEngineMinutes),
         ("MCC", stats.mccMinutes), ("Simulateur", stats.simulatorMinutes)].filter { $0.1 > 0 }
    }

    var body: some View {
        Card("Détail") {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                VStack(spacing: 5) {
                    HStack {
                        Text(line.0)
                        Spacer()
                        Text(share(line.1)).font(.caption).foregroundStyle(.secondary)
                        Text(Duration.display(line.1)).fontWeight(.medium)
                    }
                    .monospacedDigit()
                    StatsBar(fraction: stats.totalMinutes > 0 ? Double(line.1) / Double(stats.totalMinutes) : 0)
                }
            }
            if !lines.isEmpty { Divider() }
            LabeledContent("Durée moyenne d'un vol", value: Duration.display(stats.averageMinutes))
            LabeledContent("Atterrissages de jour", value: stats.dayLandings.formatted())
            LabeledContent("Atterrissages de nuit", value: stats.nightLandings.formatted())
        }
        .font(.subheadline)
    }

    private func share(_ minutes: Int) -> String {
        guard stats.totalMinutes > 0 else { return "" }
        let part = Double(minutes) / Double(stats.totalMinutes), percent = FloatingPointFormatStyle<Double>.Percent.percent.precision(.fractionLength(0))
        return part < 0.005 ? "< " + 0.01.formatted(percent) : part.formatted(percent)
    }
}

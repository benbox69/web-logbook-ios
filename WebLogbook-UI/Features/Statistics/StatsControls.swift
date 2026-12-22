import SwiftUI

extension StatsWindow {
    /// « décembre 2026 », « 2026 », « janv. 2026 – déc. 2026 »
    func title(now: Date) -> String {
        let ref = reference(now: now)
        switch period {
        case .thisMonth: return ref.formatted(.dateTime.month(.wide).year().locale(.current))
        case .thisYear: return ref.formatted(.dateTime.year().locale(.current))
        case .last12:
            let f = Date.FormatStyle.dateTime.month(.abbreviated).year().locale(.current)
            return "\((start(now: now) ?? ref).formatted(f)) – \(ref.formatted(f))"
        case .all: return String(localized: "Tout")
        }
    }
}

/// Mois ou année, avec flèches pour remonter le temps, ou période entre deux dates (tout le carnet au départ)
struct StatsPeriodBar: View {
    @Binding var window: StatsWindow
    @Binding var customRange: ClosedRange<Date>?
    let dates: [Date]
    let now: Date

    private enum Choice: Hashable { case month, year, range }
    private var choice: Binding<Choice> {
        Binding {
            if customRange != nil { return .range }
            switch window.period { case .thisMonth: return .month; case .thisYear: return .year; case .last12, .all: return .range }
        } set: { new in
            customRange = nil
            window = StatsWindow(period: new == .month ? .thisMonth : new == .year ? .thisYear : .all)
        }
    }

    /// Années qui contiennent des vols, de la plus récente à la plus ancienne
    private var years: [Int] {
        let cal = StatsWindow.calendar, current = cal.component(.year, from: now)
        return Set(dates.map { cal.component(.year, from: $0) }).union([current]).filter { $0 <= current }.sorted(by: >)
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("Période", selection: choice) {
                Text("Mois").tag(Choice.month)
                Text("Année").tag(Choice.year)
                Text("Période").tag(Choice.range)
            }
            .pickerStyle(.segmented)
            .desktopLabelsHidden()

            if choice.wrappedValue == .range {
                rangeRow
            } else {
                HStack {
                    arrow("chevron.left", "Période précédente", -1, enabled: window.hasEarlier(than: dates.min(), now: now))
                    Spacer()
                    title
                    Spacer()
                    arrow("chevron.right", "Période suivante", 1, enabled: window.offset < 0)
                }
            }
        }
    }

    /// Deux dates modifiables et les raccourcis. Sans dates choisies : du premier au dernier vol du carnet.
    private var rangeRow: some View {
        let first = min(dates.min() ?? now, now), last = max(dates.max() ?? now, now)
        let range = customRange ?? first...last
        return HStack(spacing: 8) {
            DatePicker("Du", selection: Binding(get: { range.lowerBound }, set: { customRange = $0...max($0, range.upperBound) }), displayedComponents: .date)
                .accessibilityIdentifier("stats-from")
            Image(systemName: "arrow.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            DatePicker("Au", selection: Binding(get: { range.upperBound }, set: { customRange = min($0, range.lowerBound)...$0 }), displayedComponents: .date)
                .accessibilityIdentifier("stats-to")
            Spacer(minLength: 0)
            Menu {
                Button("Tout le carnet") { customRange = nil; window = StatsWindow(period: .all) }
                Button("12 derniers mois") { 
                    // au jour près : du lendemain de la même date, un an avant, à aujourd'hui
                    let cal = StatsWindow.calendar
                    let from = cal.date(byAdding: .year, value: -1, to: now).flatMap { cal.date(byAdding: .day, value: 1, to: $0) }
                    customRange = (from ?? now)...now
                }
            } label: {
                Image(systemName: "chevron.down").font(.body.weight(.semibold)).frame(width: 44, height: 36)
                    .background(Theme.control, in: Capsule())
            }
            .accessibilityLabel("Raccourcis de période")
        }
        .labelsHidden()
        .datePickerStyle(.compact)
    }

    @ViewBuilder private var title: some View {
        let text = Text(window.title(now: now).firstUppercased).font(.headline).monospacedDigit()
        if window.period == .thisYear && years.count > 1 {
            Menu {
                ForEach(years, id: \.self) { y in
                    Button(String(y)) { window.offset = y - StatsWindow.calendar.component(.year, from: now) }
                }
            } label: {
                HStack(spacing: 4) { text; Image(systemName: "chevron.up.chevron.down").font(.caption) }
            }
            .accessibilityLabel("Année \(window.title(now: now))")
        } else {
            text
        }
    }

    private func arrow(_ icon: String, _ name: LocalizedStringKey, _ step: Int, enabled: Bool) -> some View {
        Button { window.offset += step } label: {
            Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 44, height: 36)
                .background(Theme.control, in: Capsule())
        }
        .disabled(!enabled)
        .accessibilityLabel(name)
    }
}

/// Filtres à portée de main : un critère actif devient une pastille à retirer, les autres s'ouvrent en menu
struct StatsFilterBar: View {
    @Binding var filter: StatsFilter
    let options: StatsFilterOptions

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // la période personnalisée est déjà affichée au-dessus
                let active = filter.summary { _ in "" }.filter { $0.criterion != .dates }
                ForEach(active, id: \.criterion) { item in
                    Button { filter.clear(item.criterion) } label: {
                        HStack(spacing: 4) {
                            Text(item.label).lineLimit(1)
                            Image(systemName: "xmark.circle.fill").imageScale(.small)
                        }
                        .modifier(ChipStyle(active: true))
                    }
                    .accessibilityLabel("Retirer le filtre \(item.label)")
                }
                if filter.registrations.isEmpty { menu("Aéronef", options.registrations) { filter.registrations = [$0] } }
                if filter.models.isEmpty { menu("Type", options.models) { filter.models = [$0] } }
                if filter.airports.isEmpty { menu("Aéroport", options.airports) { filter.airports = [$0] } }
                if !options.tags.isEmpty && filter.tags.isEmpty { menu("Tag", options.tags) { filter.tags = [$0] } }
                if !filter.withNight { toggle("Nuit") { filter.withNight = true } }
                if !filter.withIFR { toggle("IFR") { filter.withIFR = true } }
                if !filter.withDual { toggle("Double commande") { filter.withDual = true } }
            }
            .padding(.horizontal)
        }
        .padding(.horizontal, -16)           // défile jusqu'aux bords de l'écran
    }

    @ViewBuilder private func menu(_ title: LocalizedStringKey, _ values: [StatsFilterOptions.Option], pick: @escaping (String) -> Void) -> some View {
        if values.count > 1 {
            Menu {
                // les plus fréquents ; la liste complète est dans la feuille des filtres
                ForEach(values.prefix(15)) { o in Button("\(o.value) (\(o.count))") { pick(o.value) } }
            } label: {
                HStack(spacing: 4) { Text(title); Image(systemName: "chevron.down").imageScale(.small) }.modifier(ChipStyle(active: false))
            }
        }
    }

    private func toggle(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).modifier(ChipStyle(active: false)) }
    }
}

private struct ChipStyle: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .font(.subheadline.weight(active ? .semibold : .regular))
            .padding(.horizontal, 12).padding(.vertical, 7)
            .foregroundStyle(active ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(active ? AnyShapeStyle(.tint) : Theme.control, in: Capsule())
    }
}

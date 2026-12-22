import Foundation

nonisolated enum StatsPeriod: String, CaseIterable, Identifiable, Sendable {
    case thisMonth = "Ce mois"
    case thisYear = "Cette année"
    case last12 = "12 mois"
    case all = "Tout"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .thisMonth: String(localized: "Ce mois"); case .thisYear: String(localized: "Cette année")
        case .last12: String(localized: "12 mois"); case .all: String(localized: "Tout")
        }
    }

    /// Le vol de la date `date` entre-t-il dans la période, vue depuis `now` ?
    func contains(_ date: Date?, now: Date, calendar cal: Calendar = Calendar(identifier: .gregorian)) -> Bool {
        if self == .all { return true }
        guard let date else { return false }            // sans date, seulement dans « Tout »
        switch self {
        case .all:
            return true
        case .thisMonth:
            return cal.isDate(date, equalTo: now, toGranularity: .month)
        case .thisYear:
            return cal.isDate(date, equalTo: now, toGranularity: .year)
        case .last12:
            // du 1er jour du mois d'il y a 11 mois jusqu'à aujourd'hui
            guard let start = cal.date(byAdding: .month, value: -11, to: cal.startOfMonth(for: now)) else { return false }
            // jour entier : un vol d'aujourd'hui compte dès le matin (les dates des vols sont fixées à midi)
            return date >= start && cal.startOfDay(for: date) <= now
        }
    }
}

nonisolated extension Calendar {
    func startOfMonth(for date: Date) -> Date {
        self.date(from: dateComponents([.year, .month], from: date)) ?? date
    }
    func startOfYear(for date: Date) -> Date {
        self.date(from: dateComponents([.year], from: date)) ?? date
    }
}

/// Période affichée : une période rapide et un décalage (0 = en cours, -1 = la précédente…)
nonisolated struct StatsWindow: Equatable, Sendable {
    var period: StatsPeriod = .thisYear
    var offset = 0

    static let calendar = Calendar(identifier: .gregorian)

    /// Date depuis laquelle la période est vue : maintenant, ou la fin (à midi) de la période passée
    func reference(now: Date, calendar cal: Calendar = calendar) -> Date {
        guard offset != 0 else { return now }
        func end(of start: Date, _ unit: Calendar.Component) -> Date {
            let next = cal.date(byAdding: unit, value: 1, to: start) ?? start
            let last = cal.date(byAdding: .day, value: -1, to: next) ?? start
            return cal.date(bySettingHour: 12, minute: 0, second: 0, of: last) ?? last
        }
        switch period {
        case .thisMonth: return end(of: cal.date(byAdding: .month, value: offset, to: cal.startOfMonth(for: now)) ?? now, .month)
        case .thisYear: return end(of: cal.date(byAdding: .year, value: offset, to: cal.startOfYear(for: now)) ?? now, .year)
        case .last12: return cal.date(byAdding: .year, value: offset, to: now) ?? now
        case .all: return now
        }
    }

    /// Premier jour de la période ; nil pour « Tout »
    func start(now: Date, calendar cal: Calendar = calendar) -> Date? {
        let ref = reference(now: now, calendar: cal)
        switch period {
        case .thisMonth: return cal.startOfMonth(for: ref)
        case .thisYear: return cal.startOfYear(for: ref)
        case .last12: return cal.date(byAdding: .month, value: -11, to: cal.startOfMonth(for: ref))
        case .all: return nil
        }
    }

    /// Étendue complète de l'axe du graphique (l'année entière, même en cours) ; nil pour « Tout »
    func axis(now: Date, calendar cal: Calendar = calendar) -> ClosedRange<Date>? {
        guard let start = start(now: now, calendar: cal) else { return nil }
        let end = period == .thisMonth ? cal.date(byAdding: .month, value: 1, to: start) : cal.date(byAdding: .year, value: 1, to: start)
        return end.map { start...$0 }
    }

    /// Même portion de la période précédente : du 1er janvier au 3 novembre 2026 se compare au 1er janvier - 3 novembre 2025
    func previousRange(now: Date, calendar cal: Calendar = calendar) -> ClosedRange<Date>? {
        guard let start = start(now: now, calendar: cal) else { return nil }
        let unit: Calendar.Component = period == .thisMonth ? .month : .year
        guard let from = cal.date(byAdding: unit, value: -1, to: start) else { return nil }
        let to: Date?
        if offset == 0 || period == .last12 {
            to = cal.date(byAdding: unit, value: -1, to: reference(now: now, calendar: cal))
        } else {
            to = cal.date(byAdding: .day, value: -1, to: start)
        }
        return to.flatMap { $0 >= from ? from...$0 : nil }
    }

    /// Y a-t-il des vols avant cette période ?
    func hasEarlier(than first: Date?, now: Date, calendar cal: Calendar = calendar) -> Bool {
        guard let first, let start = start(now: now, calendar: cal) else { return false }
        return first < start
    }
}

/// Grandeur affichée par le graphique et les classements
nonisolated enum StatsMetric: String, CaseIterable, Identifiable, Sendable {
    case hours, flights, landings, distance
    var id: String { rawValue }
}

/// Critère de classement
nonisolated enum StatsDimension: String, CaseIterable, Identifiable, Sendable {
    case aircraft, model, airport, pic, tag
    var id: String { rawValue }
}

/// Cumuls d'un groupe de vols (une barre du graphique, une ligne d'un classement)
nonisolated struct StatsTotals: Sendable, Equatable {
    var minutes = 0, night = 0, flights = 0, dayLandings = 0, nightLandings = 0
    var distance = 0.0
    var landings: Int { dayLandings + nightLandings }

    mutating func add(_ f: Flight) {
        minutes += f.totalMinutes; night += f.nightMinutes; flights += 1
        dayLandings += f.landings.day; nightLandings += f.landings.night; distance += f.distance
    }
    /// Heures, vols, atterrissages ou milles
    func value(_ metric: StatsMetric) -> Double {
        switch metric {
        case .hours: Double(minutes) / 60
        case .flights: Double(flights)
        case .landings: Double(landings)
        case .distance: distance
        }
    }
}

nonisolated struct Statistics: Sendable {

    enum Granularity: Sendable { case day, month, year }

    struct Bucket: Identifiable, Sendable {
        let date: Date
        let totals: StatsTotals
        var minutes: Int { totals.minutes }
        var id: Date { date }
    }
    struct AircraftStat: Identifiable, Sendable {
        let reg: String
        let model: String
        let minutes: Int
        let flights: Int
        var id: String { reg + "|" + model }
        var label: String { reg.isEmpty ? model : reg }
    }
    struct Rank: Identifiable, Sendable {
        let key: String
        let totals: StatsTotals
        var id: String { key }
    }
    struct AirportStat: Identifiable, Sendable {
        let code: String
        let count: Int
        var id: String { code }
    }

    var flightCount = 0
    var totalMinutes = 0
    var nightMinutes = 0
    var ifrMinutes = 0
    var picMinutes = 0
    var dualMinutes = 0
    var coPilotMinutes = 0
    var instructorMinutes = 0
    var mccMinutes = 0
    var crossCountryMinutes = 0
    var singleEngineMinutes = 0
    var multiEngineMinutes = 0
    var simulatorMinutes = 0
    var dayLandings = 0
    var nightLandings = 0
    var distance = 0.0
    var byAircraft: [AircraftStat] = []
    var byAirport: [AirportStat] = []
    var series: [Bucket] = []
    var granularity: Granularity = .month

    var dayMinutes: Int { max(0, totalMinutes - nightMinutes) }
    var averageMinutes: Int { flightCount == 0 ? 0 : Int((Double(totalMinutes) / Double(flightCount)).rounded()) }
    var landings: Int { dayLandings + nightLandings }

    var totals: StatsTotals {
        StatsTotals(minutes: totalMinutes, night: nightMinutes, flights: flightCount,
                    dayLandings: dayLandings, nightLandings: nightLandings, distance: distance)
    }

    /// Vols de la période qui répondent aux filtres (la période personnalisée du filtre remplace `period`)
    static func select(flights all: [Flight], period: StatsPeriod, now: Date = Date(), filter: StatsFilter = StatsFilter(),
                       categories: [String: Set<String>] = [:], calendar cal: Calendar = Calendar(identifier: .gregorian)) -> [Flight] {
        let selected = filter.isActive ? all.filter { filter.matches($0, categories: categories) } : all
        guard let range = filter.dateRange else { return selected.filter { period.contains($0.dateValue, now: now, calendar: cal) } }
        let from = cal.startOfDay(for: range.lowerBound), to = cal.startOfDay(for: range.upperBound)
        return selected.filter { f in
            guard let d = f.dateValue else { return false }
            let day = cal.startOfDay(for: d)
            return day >= from && day <= to
        }
    }

    /// Classement des vols selon un critère, du plus grand au plus petit pour la grandeur choisie.
    /// Aéroports : un vol compte une fois par aéroport touché ; simulateurs exclus des aéroports et des immatriculations.
    static func ranking(_ flights: [Flight], by dimension: StatsDimension, metric: StatsMetric) -> [Rank] {
        var groups: [String: StatsTotals] = [:]
        for f in flights {
            let keys: Set<String> = switch dimension {
            case .aircraft: f.isSimulator ? [] : [f.aircraft.reg.isEmpty ? f.aircraft.model : f.aircraft.reg]
            case .model: [f.isSimulator ? f.sim.type : f.aircraft.model]
            case .airport: f.isSimulator ? [] : [f.departure.place, f.arrival.place]
            case .pic: [f.picName]
            case .tag: Set(f.tagList)
            }
            for k in keys where !k.isEmpty { groups[k, default: StatsTotals()].add(f) }
        }
        return groups.map { Rank(key: $0.key, totals: $0.value) }.sorted {
            let a = $0.totals.value(metric), b = $1.totals.value(metric)
            return a != b ? a > b : $0.key < $1.key
        }
    }

    /// - Parameters:
    ///   - filter: critères supplémentaires ; sa période personnalisée, si présente, remplace `period`
    ///   - categories: catégories par immatriculation (`StatsFilter.categoryMap`), pour le filtre par catégorie
    static func compute(flights all: [Flight], period: StatsPeriod, now: Date = Date(),
                        filter: StatsFilter = StatsFilter(), categories: [String: Set<String>] = [:],
                        calendar: Calendar = Calendar(identifier: .gregorian)) -> Statistics {
        let cal = calendar
        let flights = select(flights: all, period: period, now: now, filter: filter, categories: categories, calendar: cal)

        var s = Statistics()
        s.flightCount = flights.count

        var aircraft: [String: (reg: String, model: String, minutes: Int, flights: Int)] = [:]
        var airports: [String: Int] = [:]
        var perBucket: [Date: StatsTotals] = [:]

        // Granularité du graphique
        let dates = flights.compactMap(\.dateValue)
        let first = dates.min(), last = dates.max()
        if let range = filter.dateRange {
            let days = cal.dateComponents([.day], from: range.lowerBound, to: range.upperBound).day ?? 0
            let months = cal.dateComponents([.month], from: range.lowerBound, to: range.upperBound).month ?? 0
            s.granularity = days <= 45 ? .day : (months > 36 ? .year : .month)
        } else {
            switch period {
            case .thisMonth: s.granularity = .day
            case .thisYear, .last12: s.granularity = .month
            case .all:
                if let first, let last,
                   let months = cal.dateComponents([.month], from: first, to: last).month, months > 36 {
                    s.granularity = .year
                } else {
                    s.granularity = .month
                }
            }
        }
        let component: Calendar.Component = {
            switch s.granularity { case .day: .day; case .month: .month; case .year: .year }
        }()

        func bucketStart(_ date: Date) -> Date {
            switch s.granularity {
            case .day: return cal.startOfDay(for: date)
            case .month: return cal.startOfMonth(for: date)
            case .year: return cal.startOfYear(for: date)
            }
        }

        for f in flights {
            let minutes = f.totalMinutes
            s.totalMinutes += minutes
            s.nightMinutes += f.nightMinutes
            s.ifrMinutes += f.ifrMinutes
            s.picMinutes += f.picMinutes
            s.dualMinutes += f.dualMinutes
            s.coPilotMinutes += Duration.minutes(from: f.time.coPilot)
            s.instructorMinutes += Duration.minutes(from: f.time.instructor)
            s.mccMinutes += Duration.minutes(from: f.time.mcc)
            s.crossCountryMinutes += Duration.minutes(from: f.time.crossCountry)
            s.singleEngineMinutes += Duration.minutes(from: f.time.se)
            s.multiEngineMinutes += Duration.minutes(from: f.time.me)
            if f.isSimulator { s.simulatorMinutes += minutes }
            s.dayLandings += f.landings.day
            s.nightLandings += f.landings.night
            s.distance += f.distance

            if !f.isSimulator {
                let key = f.aircraft.reg + "|" + f.aircraft.model
                var entry = aircraft[key] ?? (f.aircraft.reg, f.aircraft.model, 0, 0)
                entry.minutes += minutes; entry.flights += 1
                aircraft[key] = entry
                for code in [f.departure.place, f.arrival.place] where !code.isEmpty {
                    airports[code, default: 0] += 1
                }
            }
            if let d = f.dateValue { perBucket[bucketStart(d), default: StatsTotals()].add(f) }
        }

        s.byAircraft = aircraft.values
            .map { AircraftStat(reg: $0.reg, model: $0.model, minutes: $0.minutes, flights: $0.flights) }
            .sorted { $0.minutes != $1.minutes ? $0.minutes > $1.minutes : $0.label < $1.label }
        s.byAirport = airports
            .map { AirportStat(code: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.code < $1.code }

        // Série continue (les périodes sans vol valent 0)
        let rangeStart: Date?, rangeEnd: Date?
        if let range = filter.dateRange {
            rangeStart = bucketStart(range.lowerBound); rangeEnd = bucketStart(range.upperBound)
        } else {
        switch period {
        case .thisMonth:
            rangeStart = cal.startOfMonth(for: now); rangeEnd = cal.startOfDay(for: now)
        case .thisYear:
            rangeStart = cal.startOfYear(for: now); rangeEnd = cal.startOfMonth(for: now)
        case .last12:
            rangeStart = cal.date(byAdding: .month, value: -11, to: cal.startOfMonth(for: now))
            rangeEnd = cal.startOfMonth(for: now)
        case .all:
            rangeStart = first.map(bucketStart); rangeEnd = last.map(bucketStart)
        }
        }
        if var cursor = rangeStart, let end = rangeEnd {
            var guardCount = 0
            while cursor <= end, guardCount < 5000 {
                s.series.append(Bucket(date: cursor, totals: perBucket[cursor] ?? StatsTotals()))
                guard let next = cal.date(byAdding: component, value: 1, to: cursor) else { break }
                cursor = next; guardCount += 1
            }
        }
        return s
    }
}

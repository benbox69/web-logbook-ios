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
            return date >= start && date <= now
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

nonisolated struct Statistics: Sendable {

    enum Granularity: Sendable { case day, month, year }

    struct Bucket: Identifiable, Sendable {
        let date: Date
        let minutes: Int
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

    /// - Parameters:
    ///   - filter: critères supplémentaires ; sa période personnalisée, si présente, remplace `period`
    ///   - categories: catégories par immatriculation (`StatsFilter.categoryMap`), pour le filtre par catégorie
    static func compute(flights all: [Flight], period: StatsPeriod, now: Date = Date(),
                        filter: StatsFilter = StatsFilter(), categories: [String: Set<String>] = [:],
                        calendar: Calendar = Calendar(identifier: .gregorian)) -> Statistics {
        let cal = calendar
        let selected = filter.isActive ? all.filter { filter.matches($0, categories: categories) } : all
        let flights: [Flight]
        if let range = filter.dateRange {
            let from = cal.startOfDay(for: range.lowerBound), to = cal.startOfDay(for: range.upperBound)
            flights = selected.filter { f in
                guard let d = f.dateValue else { return false }
                let day = cal.startOfDay(for: d)
                return day >= from && day <= to
            }
        } else {
            flights = selected.filter { period.contains($0.dateValue, now: now, calendar: cal) }
        }

        var s = Statistics()
        s.flightCount = flights.count

        var aircraft: [String: (reg: String, model: String, minutes: Int, flights: Int)] = [:]
        var airports: [String: Int] = [:]
        var perBucket: [Date: Int] = [:]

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
            if let d = f.dateValue { perBucket[bucketStart(d), default: 0] += minutes }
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
                s.series.append(Bucket(date: cursor, minutes: perBucket[cursor] ?? 0))
                guard let next = cal.date(byAdding: component, value: 1, to: cursor) else { break }
                cursor = next; guardCount += 1
            }
        }
        return s
    }
}

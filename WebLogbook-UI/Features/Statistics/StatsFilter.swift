import Foundation

/// Filtres de la page Statistiques. Plusieurs valeurs d'un même critère s'additionnent (OU) ;
/// des critères différents se combinent (ET).
nonisolated struct StatsFilter: Equatable, Sendable {

    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case all = "Tous", aircraft = "Avion", simulator = "Simulateur"
        var id: String { rawValue }
        var label: String {
            switch self { case .all: String(localized: "Tous"); case .aircraft: String(localized: "Avion"); case .simulator: String(localized: "Simulateur") }
        }
    }

    var kind: Kind = .all
    var registrations: Set<String> = []
    var models: Set<String> = []
    var categories: Set<String> = []
    var airports: Set<String> = []          // aéroport de départ OU d'arrivée
    var tags: Set<String> = []
    var picNames: Set<String> = []
    var withNight = false                   // vols avec du temps de nuit
    var withIFR = false
    var withDual = false                    // vols en double commande
    /// Période personnalisée (jours, bornes incluses) ; remplace la période rapide
    var dateRange: ClosedRange<Date>?

    var isActive: Bool { activeCount > 0 }

    /// Nombre de critères actifs (pour la pastille du bouton)
    var activeCount: Int {
        var n = 0
        if kind != .all { n += 1 }
        for set in [registrations, models, categories, airports, tags, picNames] where !set.isEmpty { n += 1 }
        for flag in [withNight, withIFR, withDual] where flag { n += 1 }
        if dateRange != nil { n += 1 }
        return n
    }

    /// Idem sans la période, qui se choisit en haut de la page
    var criteriaCount: Int { activeCount - (dateRange == nil ? 0 : 1) }

    /// Catégories par immatriculation, en minuscules (`/api/aircraft/list`, catégories séparées par des virgules)
    static func categoryMap(from aircrafts: [AircraftRecord]) -> [String: Set<String>] {
        var map: [String: Set<String>] = [:]
        for a in aircrafts {
            let cats = a.category.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            map[a.reg, default: []].formUnion(cats)
        }
        return map
    }

    /// Le vol correspond-il à tous les critères ? (la période est traitée à part)
    func matches(_ f: Flight, categories categoryMap: [String: Set<String>] = [:]) -> Bool {
        switch kind {
        case .all: break
        case .aircraft: if f.isSimulator { return false }
        case .simulator: if !f.isSimulator { return false }
        }
        if !registrations.isEmpty && !registrations.contains(f.aircraft.reg) { return false }
        if !models.isEmpty && !models.contains(f.aircraft.model) { return false }
        if !categories.isEmpty {
            let wanted = Set(categories.map { $0.lowercased() })
            guard let own = categoryMap[f.aircraft.reg], !own.isDisjoint(with: wanted) else { return false }
        }
        if !airports.isEmpty && !(airports.contains(f.departure.place) || airports.contains(f.arrival.place)) { return false }
        if !tags.isEmpty && Set(f.tagList).isDisjoint(with: tags) { return false }
        if !picNames.isEmpty && !picNames.contains(f.picName) { return false }
        if withNight && f.nightMinutes <= 0 && f.landings.night <= 0 { return false }
        if withIFR && f.ifrMinutes <= 0 { return false }
        if withDual && f.dualMinutes <= 0 { return false }
        return true
    }

    /// Libellés des critères actifs, pour les pastilles (clé = critère à effacer)
    enum Criterion: Hashable, Sendable {
        case kind, registrations, models, categories, airports, tags, picNames, night, ifr, dual, dates
    }

    func summary(dateText: (ClosedRange<Date>) -> String) -> [(criterion: Criterion, label: String)] {
        func list(_ set: Set<String>) -> String {
            let items = set.sorted()
            return items.count <= 2 ? items.joined(separator: ", ") : "\(items[0]), \(items[1]) +\(items.count - 2)"
        }
        var out: [(Criterion, String)] = []
        if kind != .all { out.append((.kind, kind.label)) }
        if !registrations.isEmpty { out.append((.registrations, list(registrations))) }
        if !models.isEmpty { out.append((.models, list(models))) }
        if !categories.isEmpty { out.append((.categories, list(categories))) }
        if !airports.isEmpty { out.append((.airports, list(airports))) }
        if !tags.isEmpty { out.append((.tags, "#" + list(tags))) }
        if !picNames.isEmpty { out.append((.picNames, String(localized: "PIC") + " " + list(picNames))) }
        if withNight { out.append((.night, String(localized: "Avec nuit"))) }
        if withIFR { out.append((.ifr, String(localized: "Avec IFR"))) }
        if withDual { out.append((.dual, String(localized: "Double commande"))) }
        if let r = dateRange { out.append((.dates, dateText(r))) }
        return out
    }

    mutating func clear(_ criterion: Criterion) {
        switch criterion {
        case .kind: kind = .all
        case .registrations: registrations = []
        case .models: models = []
        case .categories: categories = []
        case .airports: airports = []
        case .tags: tags = []
        case .picNames: picNames = []
        case .night: withNight = false
        case .ifr: withIFR = false
        case .dual: withDual = false
        case .dates: dateRange = nil
        }
    }
}

/// Valeurs proposées dans les filtres : celles qui existent dans le logbook, de la plus fréquente à la moins fréquente
nonisolated struct StatsFilterOptions: Sendable {
    struct Option: Identifiable, Hashable, Sendable {
        let value: String
        let count: Int
        var id: String { value }
    }

    var registrations: [Option] = []
    var models: [Option] = []
    var categories: [Option] = []
    var airports: [Option] = []
    var tags: [Option] = []
    var picNames: [Option] = []

    init() {}

    init(flights: [Flight], aircrafts: [AircraftRecord]) {
        func ranked(_ counts: [String: Int]) -> [Option] {
            counts.filter { !$0.key.isEmpty }
                .map { Option(value: $0.key, count: $0.value) }
                .sorted { $0.count != $1.count ? $0.count > $1.count : $0.value.localizedCaseInsensitiveCompare($1.value) == .orderedAscending }
        }
        var reg: [String: Int] = [:], model: [String: Int] = [:], airport: [String: Int] = [:]
        var tag: [String: Int] = [:], pic: [String: Int] = [:], cat: [String: Int] = [:]
        let categoryMap = StatsFilter.categoryMap(from: aircrafts)
        // casse d'origine des catégories (« SEP ») plutôt que la version en minuscules
        var original: [String: String] = [:]
        for a in aircrafts { for c in a.category.split(separator: ",") {
            let t = c.trimmingCharacters(in: .whitespaces); if !t.isEmpty { original[t.lowercased()] = t } } }

        for f in flights {
            if !f.aircraft.reg.isEmpty { reg[f.aircraft.reg, default: 0] += 1 }
            if !f.aircraft.model.isEmpty { model[f.aircraft.model, default: 0] += 1 }
            if !f.isSimulator {
                for p in Set([f.departure.place, f.arrival.place]) where !p.isEmpty { airport[p, default: 0] += 1 }
            }
            for t in f.tagList { tag[t, default: 0] += 1 }
            if !f.picName.isEmpty { pic[f.picName, default: 0] += 1 }
            for c in categoryMap[f.aircraft.reg] ?? [] { cat[original[c] ?? c, default: 0] += 1 }
        }
        registrations = ranked(reg); models = ranked(model); airports = ranked(airport)
        tags = ranked(tag); picNames = ranked(pic); categories = ranked(cat)
    }
}

import Foundation

// MARK: - Données du serveur

/// Règle de currency, telle que stockée par le serveur 4.x (`GET /api/currency/list`).
/// Le serveur ne fait QUE stocker les règles : « suis-je à jour ? » est calculé par le client
/// (l'interface web en JavaScript, ici `CurrencyEngine`).
nonisolated struct CurrencyRule: Decodable, Identifiable, Hashable, Sendable {
    struct TimeFrame: Hashable, Sendable {
        var unit = "days"           // days | calendar_months | calendar_years | since | all_time
        var value = 0
        var since = ""              // JJ/MM/AAAA, pour « since »
    }
    struct SubMetric: Hashable, Sendable {
        var metric = ""
        var comparison = ">="
        var targetValue = 0.0
    }

    let uuid: String
    let name: String
    let metric: String
    let targetValue: Double
    let comparison: String
    let timeFrame: TimeFrame
    let filters: String
    let subMetrics: [SubMetric]

    var id: String { uuid }

    enum CodingKeys: String, CodingKey {
        case uuid, name, metric, targetValue, comparison, timeFrame, filters, subMetrics
    }
    enum TimeFrameKeys: String, CodingKey { case unit, value, since }

    init(uuid: String, name: String, metric: String, targetValue: Double, comparison: String,
         timeFrame: TimeFrame, filters: String, subMetrics: [SubMetric]) {
        self.uuid = uuid; self.name = name; self.metric = metric; self.targetValue = targetValue
        self.comparison = comparison; self.timeFrame = timeFrame; self.filters = filters; self.subMetrics = subMetrics
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        metric = (try? c.decodeIfPresent(String.self, forKey: .metric)) ?? ""
        targetValue = Self.number(c, .targetValue)
        comparison = (try? c.decodeIfPresent(String.self, forKey: .comparison)) ?? ">="
        filters = (try? c.decodeIfPresent(String.self, forKey: .filters)) ?? ""

        var tf = TimeFrame()
        if let t = try? c.nestedContainer(keyedBy: TimeFrameKeys.self, forKey: .timeFrame) {
            tf.unit = (try? t.decodeIfPresent(String.self, forKey: .unit)) ?? "days"
            tf.value = Int(Self.number(t, .value))
            tf.since = (try? t.decodeIfPresent(String.self, forKey: .since)) ?? ""
        }
        timeFrame = tf

        // `sub_metrics` est du JSON stocké dans un texte (ou déjà un tableau)
        if let text = try? c.decodeIfPresent(String.self, forKey: .subMetrics) {
            subMetrics = Self.parseSubMetrics(Data(text.utf8))
        } else if let list = try? c.decodeIfPresent([SubMetricJSON].self, forKey: .subMetrics) {
            subMetrics = list.map(\.value)
        } else {
            subMetrics = []
        }
    }

    private struct SubMetricJSON: Decodable {
        let value: SubMetric
        enum K: String, CodingKey { case metric, comparison, targetValue }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            value = SubMetric(metric: (try? c.decodeIfPresent(String.self, forKey: .metric)) ?? "",
                              comparison: (try? c.decodeIfPresent(String.self, forKey: .comparison)) ?? ">=",
                              targetValue: CurrencyRule.number(c, .targetValue))
        }
    }

    /// Nombre ou texte numérique → Double (0 si absent ou illisible)
    private static func number<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double {
        if let d = try? c.decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? c.decodeIfPresent(String.self, forKey: key), let d = Double(s.trimmingCharacters(in: .whitespaces)) { return d }
        return 0
    }

    /// Illisible ou pas un tableau → aucune sous-métrique (comme l'interface web)
    static func parseSubMetrics(_ data: Data) -> [SubMetric] {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase      // `target_value` dans le JSON stocké par le serveur
        guard !data.isEmpty, let list = try? decoder.decode([SubMetricJSON].self, from: data) else { return [] }
        return list.map(\.value)
    }
}

/// Aéronef avec ses catégories (`GET /api/aircraft/list`), pour les filtres des règles
nonisolated struct AircraftRecord: Decodable, Identifiable, Hashable, Sendable {
    var id: String { reg }
    let reg: String
    let model: String
    let category: String            // toutes les catégories (type + personnalisées)
    let modelCategory: String       // celles du type d'aéronef
    let customCategory: String      // celles propres à cet aéronef

    enum CodingKeys: String, CodingKey { case reg, model, category, modelCategory, customCategory }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        reg = (try? c.decodeIfPresent(String.self, forKey: .reg)) ?? ""
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? ""
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        modelCategory = (try? c.decodeIfPresent(String.self, forKey: .modelCategory)) ?? ""
        customCategory = (try? c.decodeIfPresent(String.self, forKey: .customCategory)) ?? ""
    }
}

// MARK: - Calcul

/// Calcul de la currency. Reprise ligne à ligne de l'interface web de la 4.10.0
/// (`app/ui/src/components/Currency/helpers.jsx`, dayjs).
///
/// Particularités reprises à l'identique :
/// - un filtre de catégorie qui ne correspond à AUCUN aéronef ne filtre rien (tous les vols comptent) ;
/// - la fenêtre « en jours » est évaluée avec l'heure courante, celle de l'expiration à minuit.
nonisolated struct CurrencyEngine: Sendable {

    struct SubResult: Hashable, Sendable {
        let metric: String
        let comparison: String
        let targetValue: Double
        let current: Double
        let meetsRequirement: Bool
        let percent: Double
    }

    struct Evaluation: Hashable, Sendable {
        let current: Double
        let meetsRequirement: Bool
        let mainMeets: Bool
        let subResults: [SubResult]
    }

    /// Tolérance sur les comparaisons : les durées sont sommées en heures décimales (h + min/60),
    /// et 3 × 1:40 peut donner 4,9999999999 au lieu de 5. Plus indulgent que le JavaScript sur ce seul point.
    static let epsilon = 1e-9

    let calendar: Calendar
    init(calendar: Calendar = Calendar(identifier: .gregorian)) { self.calendar = calendar }

    // MARK: Valeurs d'un vol

    /// Équivalent de `parseMetricValue` : "2:30" → 2,5 ; "1.5" → 1,5 ; vide → 0
    static func parseMetricValue(_ value: String) -> Double {
        if value.contains(":") {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard let h = jsNumber(parts[0]), let m = parts.count > 1 ? jsNumber(parts[1]) : nil else { return 0 }
            return h + m / 60
        }
        return parseFloatPrefix(value)
    }

    /// `Number(texte)` : vide → 0, illisible → nil (NaN)
    private static func jsNumber(_ s: Substring) -> Double? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return 0 }
        guard t.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-" || $0 == "+") }) else { return nil }
        return Double(t)
    }

    /// `parseFloat(texte) || 0` : plus long préfixe numérique
    private static func parseFloatPrefix(_ s: String) -> Double {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let r = t.range(of: #"^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?"#, options: .regularExpression),
              let d = Double(t[r]), d.isFinite else { return 0 }
        return d
    }

    /// Valeur d'une métrique pour un vol (heures décimales ou nombre d'atterrissages)
    static func metricValue(_ f: Flight, _ metric: String) -> Double {
        switch metric {
        case "landings.all": return Double(f.landings.day) + Double(f.landings.night)
        case "landings.day": return Double(f.landings.day)
        case "landings.night": return Double(f.landings.night)
        case "time.total_time": return parseMetricValue(f.time.total)
        case "time.se_time": return parseMetricValue(f.time.se)
        case "time.me_time": return parseMetricValue(f.time.me)
        case "time.mcc_time": return parseMetricValue(f.time.mcc)
        case "time.night_time": return parseMetricValue(f.time.night)
        case "time.ifr_time": return parseMetricValue(f.time.ifr)
        case "time.pic_time": return parseMetricValue(f.time.pic)
        case "time.co_pilot_time": return parseMetricValue(f.time.coPilot)
        case "time.dual_time": return parseMetricValue(f.time.dual)
        case "time.instructor_time": return parseMetricValue(f.time.instructor)
        case "time.cc_time": return parseMetricValue(f.time.crossCountry)
        case "sim.time": return parseMetricValue(f.sim.time)
        default: return 0
        }
    }

    // MARK: Dates (équivalents dayjs)

    /// Date du vol à minuit, heure locale (`dayjs(date, "DD/MM/YYYY")`)
    func flightDay(_ f: Flight) -> Date? {
        guard let d = FlightDate.parse(f.date) ?? FlightDate.parse(f.mDate) else { return nil }
        return calendar.startOfDay(for: d)
    }

    private func add(_ d: Date, _ n: Int, _ unit: Calendar.Component) -> Date {
        if unit == .month { return calendar.dayjsAddMonths(d, n) }       // pas celui de Foundation (voir Expiry.swift)
        return calendar.date(byAdding: unit, value: n, to: d) ?? d
    }
    private func startOfMonth(_ d: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? d
    }
    private func jan1(_ year: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date.distantPast
    }

    /// Début de la période de la règle. nil = date illisible (rien n'est exclu, comme dayjs)
    func startDate(_ tf: CurrencyRule.TimeFrame, now: Date) -> Date? {
        switch tf.unit {
        case "calendar_months":
            return startOfMonth(add(now, -tf.value, .month))
        case "calendar_years":
            return jan1(calendar.component(.year, from: now) - (tf.value - 1))
        case "since":
            guard let d = FlightDate.parse(tf.since) else { return nil }
            return calendar.startOfDay(for: d)
        case "all_time":
            return calendar.date(from: DateComponents(year: 1903, month: 12, day: 17))
        default:
            return add(now, -tf.value, .day)         // avec l'heure courante, comme dayjs().subtract()
        }
    }

    /// Date d'expiration d'après le dernier événement (atterrissages)
    private func endDate(_ tf: CurrencyRule.TimeFrame, lastEvent: Date) -> Date {
        switch tf.unit {
        case "calendar_months": return startOfMonth(add(lastEvent, tf.value, .month))
        case "calendar_years": return jan1(calendar.component(.year, from: lastEvent) + tf.value)
        default: return add(lastEvent, tf.value, .day)
        }
    }

    // MARK: Comparaisons

    static func compare(_ left: Double, _ op: String, _ right: Double) -> Bool {
        switch op {
        case ">=": return left >= right - epsilon
        case ">": return left > right + epsilon
        case "=": return abs(left - right) <= epsilon
        case "<": return left < right - epsilon
        case "<=": return left <= right + epsilon
        default: return false
        }
    }

    // MARK: Filtres

    /// Immatriculations des aéronefs dont une catégorie figure dans le filtre
    static func registrations(matching filters: String, in aircrafts: [AircraftRecord]) -> Set<String> {
        let wanted = filters.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        guard !wanted.isEmpty else { return [] }
        var regs = Set<String>()
        for a in aircrafts {
            let cats = a.category.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
            if wanted.contains(where: { cats.contains($0) }) { regs.insert(a.reg) }
        }
        return regs
    }

    /// Vols retenus par le filtre. Filtre vide OU sans aucun aéronef correspondant → tous les vols (comportement de l'interface web).
    func filtered(_ flights: [Flight], rule: CurrencyRule, aircrafts: [AircraftRecord]) -> [Flight] {
        let regs = Self.registrations(matching: rule.filters, in: aircrafts)
        return flights.filter { regs.isEmpty || regs.contains($0.aircraft.reg) }
    }

    // MARK: Évaluation

    /// nil quand le logbook est vide (comme l'interface web)
    func evaluate(flights: [Flight], rule: CurrencyRule, aircrafts: [AircraftRecord], now: Date) -> Evaluation? {
        guard !flights.isEmpty else { return nil }
        let since = startDate(rule.timeFrame, now: now)

        let qualifying = filtered(flights, rule: rule, aircrafts: aircrafts).filter { f in
            guard let d = flightDay(f) else { return false }
            if let since, d < since { return false }
            return true
        }

        let total = qualifying.reduce(0.0) { $0 + Self.metricValue($1, rule.metric) }
        let mainMeets = Self.compare(total, rule.comparison, rule.targetValue)

        let tied = qualifying.filter { Self.metricValue($0, rule.metric) > 0 }
        let subs: [SubResult] = rule.subMetrics.map { sub in
            let subTotal = tied.reduce(0.0) { $0 + Self.metricValue($1, sub.metric) }
            let meets = Self.compare(subTotal, sub.comparison, sub.targetValue)
            let percent = (sub.targetValue == 0 && subTotal > 0) ? 100 : (subTotal / (sub.targetValue == 0 ? 1 : sub.targetValue)) * 100
            return SubResult(metric: sub.metric, comparison: sub.comparison, targetValue: sub.targetValue,
                             current: subTotal, meetsRequirement: meets, percent: percent)
        }
        return Evaluation(current: total, meetsRequirement: mainMeets && subs.allSatisfy(\.meetsRequirement),
                          mainMeets: mainMeets, subResults: subs)
    }

    // MARK: Expiration

    private struct Dated { let day: Date; let amount: Double }

    private func singleMetricExpiry(_ flights: [Flight], metric: String, comparison: String, target: Double,
                                    tf: CurrencyRule.TimeFrame, now: Date) -> Date? {
        guard !flights.isEmpty, !metric.isEmpty else { return nil }
        if tf.unit == "since" || tf.unit == "all_time" { return nil }

        if metric.hasPrefix("landings") {
            func count(_ f: Flight) -> Int {
                switch metric {
                case "landings.day": return f.landings.day
                case "landings.night": return f.landings.night
                default: return f.landings.day + f.landings.night
                }
            }
            var events: [Date] = []
            for f in flights {
                guard let d = flightDay(f) else { continue }
                events.append(contentsOf: Array(repeating: d, count: max(0, count(f))))
            }
            let needed = Int(target)
            if events.count < needed { return nil }
            events.sort(by: >)
            let index = needed != 0 ? needed - 1 : 0
            guard index < events.count else { return nil }
            return endDate(tf, lastEvent: events[index])
        }

        // Durées : seulement pour une fenêtre glissante en jours
        guard tf.unit == "days", tf.value > 0 else { return nil }
        let windowDays = tf.value
        guard comparison == ">=" || comparison == ">" else { return nil }
        func ok(_ v: Double) -> Bool { comparison == ">=" ? v >= target - Self.epsilon : v > target + Self.epsilon }

        let today = calendar.startOfDay(for: now)
        let windowStart = add(add(today, -windowDays, .day), 1, .day)

        let all: [Dated] = flights.enumerated().compactMap { i, f in
            guard let d = flightDay(f) else { return nil }
            let amount = Self.metricValue(f, metric)
            return (amount.isNaN || amount <= 0) ? nil : Dated(day: d, amount: amount)
        }
        // tri croissant par date, stable (comme Array.sort de JavaScript)
        let sortedAll = all.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element)
        let inWindow = sortedAll.filter { $0.day >= windowStart && $0.day <= today }
        let total = inWindow.reduce(0.0) { $0 + $1.amount }

        if !ok(total) {
            // Pas à jour aujourd'hui : dernière date à laquelle la règle était encore remplie
            var left = 0, sum = 0.0
            var lastExpiry: Date?
            for right in 0..<sortedAll.count {
                let rightDate = sortedAll[right].day
                sum += sortedAll[right].amount
                let edge = add(rightDate, -(windowDays - 1), .day)
                while left <= right && sortedAll[left].day < edge {
                    sum -= sortedAll[left].amount
                    left += 1
                }
                if ok(sum) { lastExpiry = add(rightDate, windowDays, .day) }
            }
            return lastExpiry
        }

        // À jour : le plus vieux vol nécessaire (en partant du plus récent) sort de la fenêtre à cette date
        var running = 0.0
        for i in stride(from: inWindow.count - 1, through: 0, by: -1) {
            running += inWindow[i].amount
            if ok(running) { return add(inWindow[i].day, windowDays, .day) }
        }
        return nil
    }

    /// Date jusqu'à laquelle la règle est remplie (passée = « était à jour jusqu'au »), nil = pas d'expiration
    func expiry(flights: [Flight], rule: CurrencyRule, aircrafts: [AircraftRecord], now: Date) -> Date? {
        guard !flights.isEmpty, !rule.metric.isEmpty else { return nil }
        let kept = filtered(flights, rule: rule, aircrafts: aircrafts)

        var expiries: [Date?] = [singleMetricExpiry(kept, metric: rule.metric, comparison: rule.comparison,
                                                    target: rule.targetValue, tf: rule.timeFrame, now: now)]
        if !rule.subMetrics.isEmpty {
            let tied = kept.filter { Self.metricValue($0, rule.metric) > 0 }
            for sub in rule.subMetrics {
                expiries.append(singleMetricExpiry(tied, metric: sub.metric, comparison: sub.comparison,
                                                   target: sub.targetValue, tf: rule.timeFrame, now: now))
            }
        }
        return expiries.compactMap { $0 }.min()
    }

    // MARK: Affichage

    enum Level: String, Sendable { case success, warning, error }

    /// `getStatusBarColor`
    static func level(meets: Bool, percent: Double, comparison: String) -> Level {
        if comparison == ">=" || comparison == ">" {
            if meets { return .success }
            return percent >= 75 ? .warning : .error
        }
        if comparison == "<=" || comparison == "<" {
            return percent >= 75 ? .warning : .success
        }
        return meets ? .success : .error
    }

    /// `getPercent` du tableau de l'interface web
    static func percent(current: Double, target: Double) -> Double {
        target == 0 ? (current > 0 ? 100 : 0) : (current / target) * 100
    }
}

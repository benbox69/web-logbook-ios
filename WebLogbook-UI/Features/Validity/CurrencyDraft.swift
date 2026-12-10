import Foundation

/// Corps JSON de `POST /api/currency/new` et `PUT /api/currency/{uuid}` (`models.Currency` côté serveur).
nonisolated struct CurrencyPayload: Encodable, Sendable {
    struct TimeFrame: Encodable, Sendable { var unit: String; var value: Int; var since: String }
    var uuid: String
    var name: String
    var metric: String
    var targetValue: Int
    var timeFrame: TimeFrame
    var comparison: String
    var filters: String
    var subMetrics: String
    enum CodingKeys: String, CodingKey {
        case uuid, name, metric, comparison, filters
        case targetValue = "target_value", timeFrame = "time_frame", subMetrics = "sub_metrics"
    }
}

/// Règle de currency en cours de saisie
nonisolated struct CurrencyDraft: Equatable, Sendable {
    struct Sub: Equatable, Identifiable, Sendable {
        var id = String(Int(Date().timeIntervalSince1970 * 1000))
        var metric = "time.pic_time"
        var comparison = ">="
        var target = 0
    }

    static let metrics = ["time.total_time", "time.se_time", "time.me_time", "time.mcc_time", "time.night_time", "time.ifr_time",
                          "time.pic_time", "time.co_pilot_time", "time.dual_time", "time.instructor_time", "time.cc_time",
                          "landings.all", "landings.day", "landings.night", "sim.time"]
    static let comparisons = [">=", ">", "=", "<", "<="]
    static let units = ["days", "calendar_months", "calendar_years", "since", "all_time"]

    var uuid: String?                  // nil = création
    var name = ""
    var metric = "time.total_time"
    var comparison = ">="
    var target = 0
    var unit = "days"
    var value = 90
    var since: Date?
    var categories: [String] = []      // filtre sur les catégories d'aéronef
    var subs: [Sub] = []

    init() {}
    init(editing r: CurrencyRule) {
        uuid = r.uuid; name = r.name; metric = r.metric; comparison = r.comparison
        target = Int(r.targetValue.rounded()); unit = r.timeFrame.unit; value = r.timeFrame.value
        since = FlightDate.parse(r.timeFrame.since)
        categories = CategoryList.split(r.filters)
        subs = r.subMetrics.enumerated().map { Sub(id: String(Int(Date().timeIntervalSince1970 * 1000) + $0.offset),
                                                    metric: $0.element.metric, comparison: $0.element.comparison,
                                                    target: Int($0.element.targetValue.rounded())) }
    }

    var isNew: Bool { uuid == nil }

    func validate() -> [String] {
        var issues: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez le nom de la règle.")) }
        if target < 0 { issues.append(String(localized: "La valeur cible ne peut pas être négative.")) }
        if unit == "since", since == nil { issues.append(String(localized: "Indiquez la date de début.")) }
        if ["days", "calendar_months", "calendar_years"].contains(unit), value <= 0 {
            issues.append(String(localized: "La durée de la période doit être supérieure à 0."))
        }
        return issues
    }

    /// `sub_metrics` : JSON stocké dans un texte, comme le fait l'interface web
    private var subMetricsJSON: String {
        guard !subs.isEmpty else { return "" }
        let list = subs.map { ["id": $0.id, "metric": $0.metric, "comparison": $0.comparison, "target_value": $0.target] as [String: Any] }
        guard let data = try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// La cible reste en heures pour les métriques de temps, en 4.x comme en 5.x (l'interface web 5.x la multiplie par 60)
    func payload(format: ServerAPIFormat = .v4) -> CurrencyPayload {
        CurrencyPayload(uuid: uuid ?? "", name: name.trimmingCharacters(in: .whitespaces), metric: metric, targetValue: target,
                        timeFrame: .init(unit: unit, value: ["days", "calendar_months", "calendar_years"].contains(unit) ? value : 0,
                                         since: unit == "since" ? (since.map { FlightDate.serverString($0, format: format) } ?? "") : ""),
                        comparison: comparison, filters: CategoryList.join(categories), subMetrics: subMetricsJSON)
    }
}

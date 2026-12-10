import Foundation

/// Catégories d'un aéronef ou d'un type : texte séparé par des virgules côté serveur
nonisolated enum CategoryList {
    static func split(_ text: String) -> [String] {
        var seen = Set<String>(), out: [String] = []
        for part in text.split(separator: ",") {
            let t = part.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty, seen.insert(t.lowercased()).inserted { out.append(t) }
        }
        return out
    }
    static func join(_ list: [String]) -> String { split(list.joined(separator: ",")).joined(separator: ",") }
    /// Ajoute une catégorie sans doublon (insensible à la casse) ; ne fait rien si vide
    static func adding(_ name: String, to list: [String]) -> [String] {
        let t = name.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: " ")
        guard !t.isEmpty, !list.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return list }
        return list + [t]
    }
}

/// Type d'aéronef avec ses catégories et ses temps à remplir automatiquement (`GET /api/aircraft/models-categories`)
nonisolated struct AircraftType: Decodable, Identifiable, Hashable, Sendable {
    struct AutoFill: Hashable, Sendable {
        var se = false, me = false, mcc = false, ifr = false, pic = false, coPilot = false, dual = false, instructor = false
        var any: Bool { se || me || mcc || ifr || pic || coPilot || dual || instructor }
        /// Libellés des temps cochés, pour l'affichage
        var labels: [String] {
            [(se, String(localized: "Monomoteur")), (me, String(localized: "Multimoteur")), (mcc, "MCC"), (ifr, "IFR"), (pic, String(localized: "Commandant")),
             (coPilot, String(localized: "Co-pilote")), (dual, String(localized: "Double commande")), (instructor, String(localized: "Instructeur"))].filter(\.0).map(\.1)
        }
    }

    let model: String
    var category: String
    var autoFill: AutoFill
    var id: String { model }
    var categories: [String] { CategoryList.split(category) }

    enum CodingKeys: String, CodingKey { case model, category, timeFieldsAutoFill }
    enum FillKeys: String, CodingKey {
        case seTime, meTime, mccTime, ifrTime, picTime, coPilotTime, dualTime, instructorTime
    }

    init(model: String, category: String, autoFill: AutoFill = AutoFill()) {
        self.model = model; self.category = category; self.autoFill = autoFill
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = (try? c.decodeIfPresent(String.self, forKey: .model)) ?? ""
        category = (try? c.decodeIfPresent(String.self, forKey: .category)) ?? ""
        var fill = AutoFill()
        if let f = try? c.nestedContainer(keyedBy: FillKeys.self, forKey: .timeFieldsAutoFill) {
            func flag(_ k: FillKeys) -> Bool { (try? f.decodeIfPresent(Bool.self, forKey: k)) ?? false }
            fill = AutoFill(se: flag(.seTime), me: flag(.meTime), mcc: flag(.mccTime), ifr: flag(.ifrTime),
                            pic: flag(.picTime), coPilot: flag(.coPilotTime), dual: flag(.dualTime),
                            instructor: flag(.instructorTime))
        }
        autoFill = fill
    }
}

/// Corps de `PUT /api/aircraft/models-categories`
nonisolated struct AircraftTypePayload: Encodable, Sendable {
    struct Fill: Encodable, Sendable {
        let se, me, mcc, ifr, pic, coPilot, dual, instructor: Bool
        enum CodingKeys: String, CodingKey {
            case se = "se_time", me = "me_time", mcc = "mcc_time", ifr = "ifr_time", pic = "pic_time"
            case coPilot = "co_pilot_time", dual = "dual_time", instructor = "instructor_time"
        }
    }
    let model: String
    let category: String
    let fill: Fill
    enum CodingKeys: String, CodingKey { case model, category, fill = "time_fields_auto_fill" }

    init(_ t: AircraftType) {
        model = t.model
        category = CategoryList.join(t.categories)
        let a = t.autoFill
        fill = Fill(se: a.se, me: a.me, mcc: a.mcc, ifr: a.ifr, pic: a.pic, coPilot: a.coPilot, dual: a.dual, instructor: a.instructor)
    }
}

/// Corps de `PUT /api/aircraft/update`. ⚠️ Le serveur écrit aussi `model` : si on le change, TOUS les vols de
/// l'aéronef sont réécrits. L'app renvoie donc toujours le type existant, jamais un autre.
nonisolated struct AircraftPayload: Encodable, Sendable {
    let reg: String
    let model: String
    let category: String
    let modelCategory: String
    let customCategory: String
    enum CodingKeys: String, CodingKey {
        case reg, model, category, modelCategory = "model_category", customCategory = "custom_category"
    }

    init(_ a: AircraftRecord, customCategories: [String]) {
        reg = a.reg
        model = a.model                                   // inchangé, voir plus haut
        modelCategory = a.modelCategory
        customCategory = CategoryList.join(customCategories)
        category = CategoryList.join(CategoryList.split(a.modelCategory) + customCategories)
    }
}

/// Utilisation d'un aéronef, calculée sur les vols du logbook
nonisolated struct AircraftUsage: Hashable, Sendable {
    var flights = 0
    var minutes = 0
    var dayLandings = 0
    var nightLandings = 0
    var distance = 0.0
    var first: Date?
    var last: Date?

    /// Une seule passe sur les vols ; les séances de simulateur (sans immatriculation) sont ignorées
    static func byRegistration(_ flights: [Flight]) -> [String: AircraftUsage] {
        var result: [String: AircraftUsage] = [:]
        for f in flights where !f.isSimulator && !f.aircraft.reg.isEmpty {
            var u = result[f.aircraft.reg] ?? AircraftUsage()
            u.flights += 1
            u.minutes += f.totalMinutes
            u.dayLandings += f.landings.day
            u.nightLandings += f.landings.night
            u.distance += f.distance
            if let d = f.dateValue {
                if u.first == nil || d < u.first! { u.first = d }
                if u.last == nil || d > u.last! { u.last = d }
            }
            result[f.aircraft.reg] = u
        }
        return result
    }
}

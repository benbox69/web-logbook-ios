import Foundation

private extension KeyedDecodingContainer {
    /// Texte, ou nombre converti en texte, ou "" si absent / null
    nonisolated func text(_ key: Key) -> String {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        return ""
    }
    /// Durée : texte "H:MM" (4.x) tel quel, ou minutes entières (5.x) converties en "HH:MM".
    /// Le reste de l'app ne manipule ainsi qu'une seule forme.
    nonisolated func duration(_ key: Key) -> String {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i > 0 ? Duration.hhmm(i) : "" }
        if let d = try? decodeIfPresent(Double.self, forKey: key), d.isFinite, d > 0 { return Duration.hhmm(Int(d.rounded())) }
        return ""
    }
    nonisolated func int(_ key: Key) -> Int {
        (try? decodeIfPresent(Int.self, forKey: key)) ?? 0
    }
    nonisolated func double(_ key: Key) -> Double {
        (try? decodeIfPresent(Double.self, forKey: key)) ?? 0
    }
    nonisolated func nested<T: Decodable>(_ key: Key, default value: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? value
    }
}

/// Vol du logbook, tel que renvoyé par `GET /api/logbook/data` (serveurs 4.x et 5.x : voir `ServerAPIFormat`).
/// Tous les champs sont tolérants : absent ou null → valeur vide.
nonisolated struct Flight: Decodable, Identifiable, Hashable, Sendable {

    struct Leg: Decodable, Hashable, Sendable {
        var place = ""
        var time = ""
        enum CodingKeys: String, CodingKey { case place, time }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            place = c.text(.place); time = c.text(.time)
        }
    }

    struct AircraftInfo: Decodable, Hashable, Sendable {
        var model = ""
        var reg = ""
        enum CodingKeys: String, CodingKey { case model, regName }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            model = c.text(.model); reg = c.text(.regName)
        }
    }

    struct Times: Decodable, Hashable, Sendable {
        var se = "", me = "", mcc = "", total = "", night = "", ifr = ""
        var pic = "", coPilot = "", dual = "", instructor = "", crossCountry = ""
        enum CodingKeys: String, CodingKey {
            case seTime, meTime, mccTime, totalTime, nightTime, ifrTime
            case picTime, coPilotTime, dualTime, instructorTime, ccTime
        }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            se = c.duration(.seTime); me = c.duration(.meTime); mcc = c.duration(.mccTime)
            total = c.duration(.totalTime); night = c.duration(.nightTime); ifr = c.duration(.ifrTime)
            pic = c.duration(.picTime); coPilot = c.duration(.coPilotTime); dual = c.duration(.dualTime)
            instructor = c.duration(.instructorTime); crossCountry = c.duration(.ccTime)
        }
    }

    struct Landings: Decodable, Hashable, Sendable {
        var day = 0
        var night = 0
        enum CodingKeys: String, CodingKey { case day, night }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            day = c.int(.day); night = c.int(.night)
        }
    }

    struct Simulator: Decodable, Hashable, Sendable {
        var type = ""
        var time = ""
        enum CodingKeys: String, CodingKey { case type, time }
        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            type = c.text(.type); time = c.duration(.time)
        }
    }

    let uuid: String
    var id: String { uuid }
    let date: String
    let mDate: String
    let departure: Leg
    let arrival: Leg
    let aircraft: AircraftInfo
    let time: Times
    let landings: Landings
    let sim: Simulator
    let picName: String
    let remarks: String
    let distance: Double
    let customFields: String
    let tags: String
    let signature: String
    let recordNumber: Int
    let prevUuid: String
    let nextUuid: String
    let hasTrack: Int
    let attachmentsCount: Int

    enum CodingKeys: String, CodingKey {
        case uuid, date, mDate, departure, arrival, aircraft, time, landings, sim
        case picName, remarks, distance, customFields, tags, signature
        case recordNumber, prevUuid, nextUuid, hasTrack, attachmentsCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        date = c.text(.date)
        mDate = c.text(.mDate)
        departure = c.nested(.departure, default: Leg())
        arrival = c.nested(.arrival, default: Leg())
        aircraft = c.nested(.aircraft, default: AircraftInfo())
        time = c.nested(.time, default: Times())
        landings = c.nested(.landings, default: Landings())
        sim = c.nested(.sim, default: Simulator())
        picName = c.text(.picName)
        remarks = c.text(.remarks)
        distance = c.double(.distance)
        customFields = c.text(.customFields)
        tags = c.text(.tags)
        signature = c.text(.signature)
        recordNumber = c.int(.recordNumber)
        prevUuid = c.text(.prevUuid)
        nextUuid = c.text(.nextUuid)
        hasTrack = c.int(.hasTrack)
        attachmentsCount = c.int(.attachmentsCount)
    }

    // MARK: - Valeurs calculées

    /// Date du vol (m_date en priorité : format stable "YYYYMMDD" ; absent en 5.x, où `date` est "YYYY-MM-DD")
    var dateValue: Date? { FlightDate.parse(mDate) ?? FlightDate.parse(date) }

    /// Vol de simulateur : pas d'aéroports, un type et une durée de séance
    var isSimulator: Bool { departure.place.isEmpty && arrival.place.isEmpty && !sim.type.isEmpty }

    var route: String {
        isSimulator ? String(localized: "Simulateur \(sim.type)") : "\(departure.place) → \(arrival.place)"
    }

    var totalMinutes: Int {
        let flight = Duration.minutes(from: time.total)
        return isSimulator ? Duration.minutes(from: sim.time) : flight
    }
    var nightMinutes: Int { Duration.minutes(from: time.night) }
    var ifrMinutes: Int { Duration.minutes(from: time.ifr) }
    var picMinutes: Int { Duration.minutes(from: time.pic) }
    var dualMinutes: Int { Duration.minutes(from: time.dual) }

    var tagList: [String] {
        tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Texte indexé par la recherche
    var searchText: String {
        [route, date, aircraft.model, aircraft.reg, remarks, tags, picName]
            .joined(separator: " ").lowercased()
    }
}

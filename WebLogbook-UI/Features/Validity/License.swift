import Foundation

/// Licence ou qualification (`GET /api/licensing/list`). Les documents joints ne sont pas chargés.
nonisolated struct License: Decodable, Identifiable, Hashable, Sendable {
    let uuid: String
    let category: String
    let name: String
    let number: String
    let issued: String          // JJ/MM/AAAA
    let validFrom: String
    let validUntil: String
    let remarks: String
    let documentName: String

    var id: String { uuid }

    enum CodingKeys: String, CodingKey {
        case uuid, category, name, number, issued, validFrom, validUntil, remarks, documentName
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        uuid = try c.decode(String.self, forKey: .uuid)
        category = text(.category); name = text(.name); number = text(.number)
        issued = text(.issued); validFrom = text(.validFrom); validUntil = text(.validUntil)
        remarks = text(.remarks); documentName = text(.documentName)
    }

    /// Temps restant ; nil si pas de date de fin (ou illisible), comme l'interface web
    func expiry(now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Expiry? {
        Expiry.calculate(validUntil: validUntil, now: now, calendar: calendar)
    }

    enum Level: Sendable { case ok, warning, expired }

    /// Rouge si expirée, orange sous `warningDays` jours, sinon normal (règle de `LicensingTable.jsx`)
    func level(warningDays: Int, now: Date = Date(), calendar: Calendar = Calendar(identifier: .gregorian)) -> Level? {
        guard let e = expiry(now: now, calendar: calendar) else { return nil }
        if e.diffDays < 0 { return .expired }
        if e.diffDays < warningDays { return .warning }
        return .ok
    }
}

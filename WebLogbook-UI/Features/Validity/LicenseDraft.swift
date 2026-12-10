import Foundation

/// Licence en cours de saisie (création ou modification). Les dates sont optionnelles, comme dans l'interface web.
nonisolated struct LicenseDraft: Equatable, Sendable {
    var uuid: String?                // nil = création
    var category = ""
    var name = ""
    var number = ""
    var issued: Date?
    var validFrom: Date?
    var validUntil: Date?
    var remarks = ""

    init() {}
    init(editing l: License) {
        uuid = l.uuid; category = l.category; name = l.name; number = l.number
        issued = FlightDate.parse(l.issued); validFrom = FlightDate.parse(l.validFrom); validUntil = FlightDate.parse(l.validUntil)
        remarks = l.remarks
    }

    var isNew: Bool { uuid == nil }

    func validate() -> [String] {
        var issues: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez le nom de la licence.")) }
        if let from = validFrom, let until = validUntil, until < from {
            issues.append(String(localized: "La fin de validité précède son début."))
        }
        return issues
    }

    /// Champs du formulaire multipart attendus par le serveur (dates JJ/MM/AAAA en 4.x, AAAA-MM-JJ en 5.x, vides si absentes)
    func fields(format: ServerAPIFormat = .v4) -> [(String, String)] {
        func d(_ x: Date?) -> String { x.map { FlightDate.serverString($0, format: format) } ?? "" }
        var f: [(String, String)] = []
        if let uuid { f.append(("uuid", uuid)) }
        f += [("category", category.trimmingCharacters(in: .whitespaces)), ("name", name.trimmingCharacters(in: .whitespaces)),
              ("number", number.trimmingCharacters(in: .whitespaces)), ("issued", d(issued)), ("valid_from", d(validFrom)),
              ("valid_until", d(validUntil)), ("remarks", remarks.trimmingCharacters(in: .whitespacesAndNewlines))]
        return f
    }
}

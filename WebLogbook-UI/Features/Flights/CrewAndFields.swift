import Foundation

/// Personne liée à un vol, avec son rôle (`GET /api/person/persons-for-log/{uuid}`)
nonisolated struct CrewMember: Decodable, Identifiable, Hashable, Sendable {
    let uuid: String
    let firstName: String
    let middleName: String
    let lastName: String
    let role: String
    let remarks: String

    var id: String { uuid + "|" + role }
    var fullName: String { [firstName, middleName, lastName].filter { !$0.isEmpty }.joined(separator: " ") }

    enum CodingKeys: String, CodingKey { case uuid, firstName, middleName, lastName, role, remarks }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        uuid = text(.uuid); firstName = text(.firstName); middleName = text(.middleName)
        lastName = text(.lastName); role = text(.role); remarks = text(.remarks)
    }
}

/// Définition d'un champ personnalisé (`GET /api/custom-fields/list`)
nonisolated struct CustomFieldDefinition: Decodable, Identifiable, Hashable, Sendable {
    let uuid: String
    let name: String
    let type: String
    let displayOrder: Int

    var id: String { uuid }

    enum CodingKeys: String, CodingKey { case uuid, name, type, displayOrder }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = (try? c.decodeIfPresent(String.self, forKey: .uuid)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        displayOrder = (try? c.decodeIfPresent(Int.self, forKey: .displayOrder)) ?? 0
    }
}

extension Flight {
    /// Valeurs des champs personnalisés : `custom_fields` est un JSON { identifiant du champ : valeur } stocké en texte
    nonisolated var customFieldValues: [String: String] {
        guard !customFields.isEmpty, let data = customFields.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (key, value) in object {
            switch value {
            case let s as String: if !s.isEmpty { result[key] = s }
            case let n as NSNumber:
                result[key] = CFGetTypeID(n) == CFBooleanGetTypeID() ? (n.boolValue ? String(localized: "Oui") : String(localized: "Non")) : n.stringValue
            default: break
            }
        }
        return result
    }

    /// Champs renseignés pour ce vol, dans l'ordre d'affichage défini sur le serveur
    nonisolated func filledCustomFields(_ definitions: [CustomFieldDefinition]) -> [(name: String, value: String)] {
        let values = customFieldValues
        return definitions.sorted { ($0.displayOrder, $0.name) < ($1.displayOrder, $1.name) }
            .compactMap { def in values[def.uuid].map { (def.name, Self.customValue($0, type: def.type)) } }
    }

    /// Champ de type durée : "1:30" en 4.x, minutes entières en 5.x (affichées "1:30")
    nonisolated static func customValue(_ value: String, type: String) -> String {
        guard type == "duration", !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }), let m = Int(value) else { return value }
        return Duration.short(m)
    }
}

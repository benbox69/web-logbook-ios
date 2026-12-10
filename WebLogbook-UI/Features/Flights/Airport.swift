import Foundation

/// Aéroport, tel que renvoyé par `GET /api/airport/{code}` (code ICAO ou IATA, insensible à la casse).
nonisolated struct Airport: Codable, Hashable, Sendable, Identifiable {
    let icao: String
    let iata: String
    let name: String
    let city: String
    let country: String
    let elevation: Int
    let lat: Double
    let lon: Double

    var id: String { icao }

    /// Drapeau 🇫🇷 d'après le code pays ISO à 2 lettres du serveur ; vide si le code est absent ou invalide
    var flag: String { Self.flag(country: country) }

    static func flag(country: String) -> String {
        let code = country.trimmingCharacters(in: .whitespaces).uppercased()
        guard code.count == 2, code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else { return "" }
        return String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(0x1F1E6 + $0.value - 65) }))
    }

    /// Les deux coordonnées à 0 = position inconnue (le serveur ne distingue pas)
    var hasCoordinates: Bool { !(lat == 0 && lon == 0) }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        icao = (try? c.decodeIfPresent(String.self, forKey: .icao)) ?? ""
        iata = (try? c.decodeIfPresent(String.self, forKey: .iata)) ?? ""
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        city = (try? c.decodeIfPresent(String.self, forKey: .city)) ?? ""
        country = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? ""
        elevation = (try? c.decodeIfPresent(Int.self, forKey: .elevation)) ?? 0
        lat = (try? c.decodeIfPresent(Double.self, forKey: .lat)) ?? 0
        lon = (try? c.decodeIfPresent(Double.self, forKey: .lon)) ?? 0
    }
}

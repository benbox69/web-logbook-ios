import Foundation
import CoreLocation
import Observation

/// Coordonnées des aéroports utilisés dans le logbook.
/// Récupérés une fois via `/api/airport/{code}`, puis conservés sur l'appareil.
@Observable @MainActor
final class AirportStore {
    private(set) var airports: [String: Airport] = [:]   // clé : code tel qu'écrit dans le logbook
    private(set) var unknown: Set<String> = []           // introuvables (aéroport personnalisé, faute…)
    private(set) var isResolving = false

    private let api: APIClient
    private let cacheKey = "airportCache.v1"

    init(api: APIClient) {
        self.api = api
        if let data = UserDefaults.standard.data(forKey: cacheKey),
           let cached = try? JSONDecoder().decode([String: Airport].self, from: data) {
            airports = cached
        }
    }

    func coordinate(_ code: String) -> CLLocationCoordinate2D? {
        guard let a = airports[code], a.hasCoordinates else { return nil }
        return CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon)
    }

    /// Drapeau du pays de l'aéroport (vide tant qu'il n'est pas connu)
    func flag(_ code: String) -> String { airports[code]?.flag ?? "" }

    /// Charge les codes pas encore connus, quelques requêtes à la fois
    func resolve(_ codes: Set<String>) async {
        let missing = codes.filter { !$0.isEmpty && airports[$0] == nil && !unknown.contains($0) }
        guard !missing.isEmpty, !isResolving else { return }
        isResolving = true
        defer { isResolving = false }

        let list = Array(missing)
        var index = 0
        while index < list.count {
            let batch = list[index..<min(index + 8, list.count)]
            index += 8
            await withTaskGroup(of: (String, Airport?, Bool).self) { group in
                for code in batch {
                    group.addTask { [api] in
                        do { return (code, try await api.airport(code: code), true) }
                        catch { return (code, nil, false) }   // erreur réseau : on réessaiera plus tard
                    }
                }
                for await (code, airport, reachable) in group {
                    if let airport { airports[code] = airport }
                    else if reachable { unknown.insert(code) }
                }
            }
        }
        persist()
    }

    func reset() { airports = [:]; unknown = []; UserDefaults.standard.removeObject(forKey: cacheKey) }

    private func persist() {
        if let data = try? JSONEncoder().encode(airports) { UserDefaults.standard.set(data, forKey: cacheKey) }
    }
}

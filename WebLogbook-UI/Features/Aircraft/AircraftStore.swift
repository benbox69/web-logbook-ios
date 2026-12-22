import Foundation
import Observation

/// Aéronefs, types et catégories (page Aéronefs)
@Observable @MainActor
final class AircraftStore {
    private(set) var aircrafts: [AircraftRecord] = []
    private(set) var types: [AircraftType] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    private(set) var errorMessage: String?
    private(set) var cachedAt: Date?
    private(set) var typesError: String?
    var isOffline: Bool { cachedAt != nil }

    private let api: APIClient
    init(api: APIClient) { self.api = api }

    /// Le chargement continue même si l'écran qui l'a demandé disparaît : sinon la requête annulée s'afficherait comme une
    /// panne du serveur. Un second appel attend le chargement en cours.
    func load() async {
        if let loading { return await loading.value }
        let task = Task { await fetch() }
        loading = task
        await task.value
        loading = nil
    }
    private var loading: Task<Void, Never>?

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await api.aircraftBuildList()
            aircrafts = list.aircrafts.sorted { $0.reg < $1.reg }
            cachedAt = list.cachedAt
            hasLoaded = true
            errorMessage = nil
            // les types et catégories sont secondaires : une erreur ne doit pas cacher la liste des aéronefs
            do { types = try await api.aircraftTypes(); typesError = nil }
            catch { typesError = error.localizedDescription }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reset() { aircrafts = []; types = []; hasLoaded = false; errorMessage = nil; typesError = nil; cachedAt = nil }

    func aircraft(reg: String) -> AircraftRecord? { aircrafts.first { $0.reg == reg } }
    func type(model: String) -> AircraftType? { types.first { $0.model == model } }

    /// Toutes les catégories connues (suggestions), de la plus utilisée à la moins utilisée
    var knownCategories: [String] {
        var count: [String: Int] = [:], original: [String: String] = [:]
        for name in aircrafts.flatMap({ CategoryList.split($0.category) }) + types.flatMap(\.categories) {
            count[name.lowercased(), default: 0] += 1; original[name.lowercased()] = original[name.lowercased()] ?? name
        }
        return count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.compactMap { original[$0.key] }
    }

    // MARK: - Écriture (le serveur doit être d'une version validée : verrou dans APIClient)

    /// Remplace les catégories personnalisées d'un aéronef ; son type n'est jamais modifié
    func saveCustomCategories(of aircraft: AircraftRecord, _ categories: [String]) async throws {
        try await api.updateAircraft(AircraftPayload(aircraft, customCategories: categories))
        await load()
        let saved = CategoryList.split(self.aircraft(reg: aircraft.reg)?.customCategory ?? "")
        guard saved.map({ $0.lowercased() }) == CategoryList.split(CategoryList.join(categories)).map({ $0.lowercased() }) else {
            throw APIError.server(String(localized: "Le serveur n'a pas enregistré les catégories."))
        }
    }

    /// Remplace les catégories et le remplissage automatique d'un type
    func save(type: AircraftType) async throws {
        try await api.updateAircraftType(AircraftTypePayload(type))
        await load()
        // le serveur répond « ok » même si le type n'existe pas : on vérifie ce qui est réellement enregistré
        guard let saved = self.type(model: type.model), saved.categories.map({ $0.lowercased() }) == type.categories.map({ $0.lowercased() }),
              saved.autoFill == type.autoFill else {
            throw APIError.server(String(localized: "Le serveur n'a pas enregistré les modifications du type."))
        }
    }
}

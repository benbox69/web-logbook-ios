import Foundation
import Observation

/// Tous les vols du logbook (une seule requête, comme l'interface web), plus les totaux.
@Observable @MainActor
final class FlightStore {
    private(set) var flights: [Flight] = []
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// Change à chaque chargement réussi (les rappels d'échéance en dépendent)
    private(set) var revision = 0
    private(set) var errorMessage: String?
    /// true quand la session ne peut pas être récupérée automatiquement
    private(set) var sessionExpired = false
    /// Données lues dans la copie locale (réseau injoignable) : date de cette copie
    private(set) var cachedAt: Date?
    var isOffline: Bool { cachedAt != nil }

    private let api: APIClient
    private var index: [String: Flight] = [:]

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
            let (result, offlineDate) = try await api.flights()
            flights = result
            cachedAt = offlineDate
            index = Dictionary(result.map { ($0.uuid, $0) }, uniquingKeysWith: { a, _ in a })
            errorMessage = nil
            sessionExpired = false
            hasLoaded = true
            revision += 1
        } catch APIError.unauthorized {
            sessionExpired = true
            errorMessage = APIError.unauthorized.errorDescription
        } catch {
            // on garde les vols déjà affichés ; l'erreur est montrée en bandeau
            errorMessage = error.localizedDescription
            if case APIError.network = error, hasLoaded, cachedAt == nil { cachedAt = Date() }   // réseau perdu en cours d'usage
        }
    }

    func reset() {
        flights = []; index = [:]; hasLoaded = false; errorMessage = nil; sessionExpired = false; cachedAt = nil
        crewCache = [:]; customFieldDefinitions = []
    }

    func flight(id: String) -> Flight? { index[id] }

    // MARK: - Totaux

    var totalMinutes: Int { flights.reduce(0) { $0 + $1.totalMinutes } }
    var nightMinutes: Int { flights.reduce(0) { $0 + $1.nightMinutes } }
    var landings: Int { flights.reduce(0) { $0 + $1.landings.day + $1.landings.night } }

    /// Minutes de vol du mois en cours
    var thisMonthMinutes: Int {
        let cal = Calendar(identifier: .gregorian)
        let now = cal.dateComponents([.year, .month], from: Date())
        return flights.reduce(0) { sum, f in
            guard let d = f.dateValue else { return sum }
            let c = cal.dateComponents([.year, .month], from: d)
            return c == now ? sum + f.totalMinutes : sum
        }
    }

    // MARK: - Écriture

    /// Enregistre un vol (création ou modification) puis recharge le logbook :
    /// le serveur recalcule numéros, chaînage et distance.
    /// - Parameter routeKnown: les deux aéroports sont connus du serveur. Sinon le serveur calculerait une distance
    ///   fausse (position 0°/0°) : à la modification d'un trajet, on écrit alors 0 plutôt qu'une valeur trompeuse.
    func save(_ draft: FlightDraft, routeKnown: Bool = true) async throws {
        guard draft.isValid else { throw APIError.invalid(draft.validate().first ?? String(localized: "Vol invalide.")) }
        if draft.isNew {
            _ = try await api.createFlight(draft.payload(format: api.format))
        } else {
            // La modification écrase la distance : on garde celle du vol, sauf si le trajet a changé
            var distance = draft.distance
            if draft.routeChanged, draft.kind == .aircraft {
                distance = !routeKnown ? 0 : (try? await api.distance(from: draft.departurePlace.trimmingCharacters(in: .whitespaces),
                                                    to: draft.arrivalPlace.trimmingCharacters(in: .whitespaces))) ?? 0
            }
            try await api.updateFlight(draft.payload(distance: distance, format: api.format))
        }
        await reload()
    }

    func delete(uuid: String) async throws {
        try await api.deleteFlight(uuid: uuid)
        await reload()
    }

    /// Minutes de nuit calculées par le serveur pour ce brouillon
    func nightMinutes(for draft: FlightDraft) async throws -> Int? {
        try await api.nightMinutes(for: draft.payload(format: api.format))
    }

    private func reload() async {
        while isLoading { try? await Task.sleep(for: .milliseconds(50)) }
        await load()
    }

    // MARK: - Suggestions tirées de l'historique

    /// Aéroports déjà utilisés, du plus fréquent au moins fréquent
    var knownPlaces: [String] {
        var count: [String: Int] = [:]
        for f in flights where !f.isSimulator {
            for p in [f.departure.place, f.arrival.place] where !p.isEmpty { count[p, default: 0] += 1 }
        }
        return count.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
    }

    struct KnownAircraft: Identifiable, Hashable {
        let reg: String
        let model: String
        var id: String { reg }
    }

    /// Aéronefs déjà utilisés, du plus récent au plus ancien (les vols arrivent triés du plus récent)
    var knownAircraft: [KnownAircraft] {
        var seen = Set<String>(), result: [KnownAircraft] = []
        for f in flights where !f.isSimulator && !f.aircraft.reg.isEmpty && seen.insert(f.aircraft.reg).inserted {
            result.append(KnownAircraft(reg: f.aircraft.reg, model: f.aircraft.model))
        }
        return result
    }

    /// Nom de PIC le plus utilisé (vide s'il n'y a aucun vol)
    var usualPICName: String {
        var count: [String: Int] = [:]
        for f in flights where !f.picName.isEmpty { count[f.picName, default: 0] += 1 }
        return count.max { $0.value < $1.value }?.key ?? ""
    }

    var knownSimulators: [String] {
        Array(Set(flights.compactMap { $0.sim.type.isEmpty ? nil : $0.sim.type })).sorted()
    }

    var knownTags: [String] {
        Array(Set(flights.flatMap(\.tagList))).sorted()
    }

    // MARK: - Équipage et champs personnalisés

    private(set) var customFieldDefinitions: [CustomFieldDefinition] = []
    /// Nom qui désigne « moi » comme commandant de bord (réglage du serveur)
    private(set) var selfPICLabel = "Self"
    private var crewCache: [String: [CrewMember]] = [:]

    func loadSelfPICLabel() async {
        if let label = try? await api.selfPICLabel() { selfPICLabel = label }
    }

    func loadCustomFields() async {
        if let defs = try? await api.customFields() { customFieldDefinitions = defs }
    }

    /// Pièces jointes d'un vol (vide hors ligne ou en cas d'erreur)
    func attachments(for flightID: String) async -> [AttachmentInfo] {
        guard !isOffline else { return [] }
        return (try? await api.flightAttachments(flightID: flightID)) ?? []
    }

    func attachmentFile(_ uuid: String) async throws -> DownloadedFile { try await api.attachmentFile(uuid: uuid) }

    /// Équipage d'un vol (vide si indisponible, par exemple hors ligne)
    func crew(for flightID: String) async -> [CrewMember] {
        if let cached = crewCache[flightID] { return cached }
        guard !isOffline, let list = try? await api.crew(forFlight: flightID) else { return [] }
        crewCache[flightID] = list
        return list
    }
}


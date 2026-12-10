import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case notWebLogbook
    case network(String)
    case unauthorized
    case notFound
    case readOnly
    case invalid(String)
    case invalidCredentials
    case tooManyAttempts
    case server(String)
    case decoding

    var errorDescription: String? {
        switch self {
        case .invalidURL: String(localized: "Adresse du serveur invalide.")
        case .notWebLogbook: String(localized: "Ce serveur ne ressemble pas à un web-logbook.")
        case .network(let m): String(localized: "Serveur injoignable : \(m)")
        case .unauthorized: String(localized: "Session expirée, reconnectez-vous.")
        case .notFound: String(localized: "Élément introuvable.")
        case .readOnly: String(localized: "Écriture désactivée : version du serveur non validée.")
        case .invalid(let m): m
        case .invalidCredentials: String(localized: "Identifiant ou mot de passe incorrect.")
        case .tooManyAttempts: String(localized: "Trop de tentatives, réessayez dans quelques instants.")
        case .server(let m): String(localized: "Erreur du serveur : \(m)")
        case .decoding: String(localized: "Réponse inattendue du serveur (version non prise en charge ?).")
        }
    }
}

/// Client de l'API de web-logbook (serveur 4.x).
/// - `/api/login` est public ; le reste exige `Authorization: Bearer <jeton>` si
///   l'authentification est activée sur le serveur.
/// - Le jeton expire après 24 h : sur un 401, `reauthenticate` est appelé une fois.
@MainActor
final class APIClient {
    private(set) var baseURL: URL?
    var token: String?
    /// Renouvelle le jeton ; faux = identifiants refusés. Lève l'erreur si le serveur n'a pas pu répondre.
    var reauthenticate: (() async throws -> Bool)?
    /// Fermé par défaut : seule la Session l'ouvre, pour une version de serveur validée.
    var writesAllowed = false
    /// Formats d'écriture (dates, durées) : fixé par la Session d'après la version du serveur
    var format: ServerAPIFormat = .v4

    private let urlSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: - Adresse

    /// "logbook.exemple.fr", "http://192.168.1.10:8081/" → URL sans "/" final ni "/api".
    /// Sans schéma, HTTPS est supposé.
    static func normalize(_ input: String) -> URL? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "https://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/api") { s.removeLast(4) }
        guard let url = URL(string: s), url.host() != nil else { return nil }
        return url
    }

    func setServer(_ url: URL?) {
        baseURL = url
        format = .v4                 // jusqu'à la lecture de la version (Session.refreshServerInfo)
        cache = url.map { OfflineCache(server: $0) }
        if url == nil { token = nil }
    }

    /// Copie locale du serveur courant (nil sans serveur)
    private(set) var cache: OfflineCache?

    // MARK: - Requêtes

    private func send(_ method: String, _ path: String, body: Data? = nil, contentType: String = "application/json",
                      authenticated: Bool = true, canRetry: Bool = true, readOnlyOK: Bool = false) async throws -> Data {
        // Dernier rempart : aucune requête d'écriture ne part sans validation de la version,
        // même si l'interface oubliait de masquer un bouton. /login est une exception (pas une écriture de données).
        if method != "GET" && path != "/login" && !readOnlyOK && !writesAllowed { throw APIError.readOnly }
        guard let baseURL, let url = URL(string: baseURL.absoluteString + "/api" + path) else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if authenticated, let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw APIError.network((error as? URLError)?.localizedDescription ?? error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else { throw APIError.notWebLogbook }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            if authenticated, canRetry, let reauthenticate, try await reauthenticate() {
                return try await send(method, path, body: body, contentType: contentType, authenticated: authenticated, canRetry: false, readOnlyOK: readOnlyOK)
            }
            throw APIError.unauthorized
        case 404:
            throw APIError.notFound
        default:
            let message = Self.serverMessage(from: data) ?? "HTTP \(http.statusCode)"
            if message.localizedCaseInsensitiveContains("invalid credentials") { throw APIError.invalidCredentials }
            if message.localizedCaseInsensitiveContains("too many") { throw APIError.tooManyAttempts }
            throw APIError.server(message)
        }
    }

    /// Le serveur répond `{"ok":false,"message":"..."}` en cas d'erreur
    private static func serverMessage(from data: Data) -> String? {
        struct Body: Decodable { let message: String? }
        return (try? JSONDecoder().decode(Body.self, from: data))?.message
            ?? String(data: data, encoding: .utf8).flatMap { $0.isEmpty ? nil : String($0.prefix(120)) }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do { return try decoder.decode(T.self, from: data) } catch { throw APIError.decoding }
    }

    // MARK: - Points d'accès

    /// true si le serveur exige une connexion.
    /// Sans jeton : 200 → authentification désactivée ; 401 → requise.
    func authRequired() async throws -> Bool {
        do {
            let data = try await send("GET", "/auth-enabled", authenticated: false)
            guard let enabled = try? decoder.decode(Bool.self, from: data) else { throw APIError.notWebLogbook }
            return enabled
        } catch APIError.unauthorized {
            return true
        } catch APIError.decoding {
            throw APIError.notWebLogbook
        }
    }

    struct LoginResult: Decodable { let token: String; let username: String }

    func login(login: String, password: String) async throws -> LoginResult {
        let body = try JSONSerialization.data(withJSONObject: ["login": login, "password": password])
        let data = try await send("POST", "/login", body: body, authenticated: false)
        return try decode(LoginResult.self, from: data)
    }

    func version() async throws -> String {
        try decode(String.self, from: try await send("GET", "/version"))
    }

    /// Réponse du serveur ; si le réseau est injoignable, la dernière copie locale (avec sa date).
    /// `cachedAt` non nil = données hors ligne.
    func getCached(_ path: String, key: String) async throws -> (data: Data, cachedAt: Date?) {
        do {
            let data = try await send("GET", path)
            cache?.write(data, key: key)
            return (data, nil)
        } catch APIError.network(let message) {
            if let saved = cache?.read(key: key) { return (saved.data, saved.date) }
            throw APIError.network(message)
        }
    }

    func flights() async throws -> (flights: [Flight], cachedAt: Date?) {
        let r = try await getCached("/logbook/data", key: "flights")
        // Le carnet entier (milliers de vols) est décodé hors du fil principal : l'interface reste fluide
        let data = r.data
        let list: [Flight]? = try await Task.detached(priority: .userInitiated) {
            let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
            do { return try d.decode([Flight]?.self, from: data) } catch { throw APIError.decoding }
        }.value
        return (list ?? [], r.cachedAt)
    }

    /// Aéroport par code ICAO ou IATA ; nil s'il est inconnu du serveur
    func airport(code: String) async throws -> Airport? {
        let escaped = code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? code
        do {
            return try decode(Airport.self, from: try await send("GET", "/airport/" + escaped))
        } catch APIError.notFound {
            return nil
        }
    }

    // MARK: - Écriture (réservée aux versions de serveur validées : voir ServerCompatibility)

    private struct WriteResponse: Decodable {
        let ok: Bool
        let message: String?
        let data: String?
    }

    private func write(_ method: String, _ path: String, _ payload: (any Encodable)?) async throws -> WriteResponse {
        let body = try payload.map { try JSONEncoder().encode($0) }
        let data = try await send(method, path, body: body)
        let response = try decode(WriteResponse.self, from: data)
        if !response.ok { throw APIError.server(response.message ?? String(localized: "refusé par le serveur")) }
        return response
    }

    /// Crée un vol ; renvoie son uuid. Le serveur calcule la distance.
    func createFlight(_ payload: FlightPayload) async throws -> String {
        let r = try await write("POST", "/logbook/new", payload)
        guard let uuid = r.data, !uuid.isEmpty else { throw APIError.decoding }
        return uuid
    }

    /// Remplace TOUS les champs du vol (distance et champs personnalisés compris) : le corps doit être complet.
    func updateFlight(_ payload: FlightPayload) async throws {
        guard let uuid = payload.uuid, !uuid.isEmpty else { throw APIError.server("vol sans identifiant") }
        _ = try await write("PUT", "/logbook/" + uuid, payload)
    }

    func deleteFlight(uuid: String) async throws {
        _ = try await write("DELETE", "/logbook/" + uuid, nil)
    }

    // MARK: - Licences et currency (écriture)

    /// Corps `multipart/form-data` (champs texte + document facultatif `document`)
    private static func multipart(fields: [(String, String)], file: DownloadedFile?, boundary: String) -> Data {
        var body = Data()
        func add(_ s: String) { body.append(Data(s.utf8)) }
        for (name, value) in fields {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
        }
        if let file {
            let safe = file.name.components(separatedBy: CharacterSet(charactersIn: "\"\\\r\n")).joined(separator: "_")
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"document\"; filename=\"\(safe)\"\r\nContent-Type: application/octet-stream\r\n\r\n")
            body.append(file.data); add("\r\n")
        }
        add("--\(boundary)--\r\n")
        return body
    }

    /// Crée (uuid nil) ou modifie une licence. Sans `file`, le document déjà joint est conservé par le serveur.
    func saveLicense(_ draft: LicenseDraft, file: DownloadedFile?) async throws {
        let boundary = "wl-" + UUID().uuidString
        let body = Self.multipart(fields: draft.fields(format: format), file: file, boundary: boundary)
        let path = draft.uuid.map { "/licensing/" + $0 } ?? "/licensing/new"
        let data = try await send(draft.uuid == nil ? "POST" : "PUT", path, body: body, contentType: "multipart/form-data; boundary=\(boundary)")
        let r = try decode(WriteResponse.self, from: data)
        if !r.ok { throw APIError.server(r.message ?? String(localized: "refusé par le serveur")) }
    }

    func deleteLicense(uuid: String) async throws { _ = try await write("DELETE", "/licensing/" + uuid, nil) }

    func deleteLicenseDocument(uuid: String) async throws { _ = try await write("DELETE", "/licensing/\(uuid)/attachment", nil) }

    /// Les routes `/currency` répondent par une simple chaîne JSON, pas par `{ok:…}` : toute réponse 2xx est un succès
    func saveCurrency(_ draft: CurrencyDraft) async throws {
        let body = try JSONEncoder().encode(draft.payload(format: format))
        _ = try await send(draft.uuid == nil ? "POST" : "PUT", draft.uuid.map { "/currency/" + $0 } ?? "/currency/new", body: body)
    }

    func deleteCurrency(uuid: String) async throws { _ = try await send("DELETE", "/currency/" + uuid) }

    // MARK: - Pièces jointes (lecture)

    func flightAttachments(flightID: String) async throws -> [AttachmentInfo] {
        try decode([AttachmentInfo]?.self, from: try await send("GET", "/attachment/list/" + flightID)) ?? []
    }

    private struct FilePayload: Decodable { let documentName: String?; let document: Data? }

    func attachmentFile(uuid: String) async throws -> DownloadedFile {
        let p = try decode(FilePayload.self, from: try await send("GET", "/attachment/" + uuid))
        guard let data = p.document, !data.isEmpty else { throw APIError.notFound }
        return DownloadedFile(name: p.documentName ?? "", data: data)
    }

    func licenseFile(uuid: String) async throws -> DownloadedFile {
        let p = try decode(FilePayload.self, from: try await send("GET", "/licensing/" + uuid))
        guard let data = p.document, !data.isEmpty else { throw APIError.notFound }
        return DownloadedFile(name: p.documentName ?? "", data: data)
    }

    // MARK: - Calculs côté serveur (lecture seule, mais via POST pour la nuit)

    /// Distance en NM entre deux aéroports (0 si l'un est inconnu)
    func distance(from: String, to: String) async throws -> Double {
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? s }
        return try decode(Double.self, from: try await send("GET", "/distance/\(enc(from))/\(enc(to))"))
    }

    /// Minutes de nuit d'un vol, ou nil si le serveur ne sait pas calculer (aéroport inconnu, heures manquantes…).
    /// Ne modifie aucune donnée : autorisé quelle que soit la version.
    func nightMinutes(for payload: FlightPayload) async throws -> Int? {
        let body = try JSONEncoder().encode(payload.forNightCalculation())
        let data = try await send("POST", "/logbook/night", body: body, readOnlyOK: true)
        guard !data.isEmpty, let r = try? decoder.decode(WriteResponse.self, from: data), r.ok,
              let text = r.data, let minutes = Int(text) else { return nil }
        return minutes
    }

    // MARK: - Validités (lecture seule)

    func currencyRules() async throws -> (rules: [CurrencyRule], cachedAt: Date?) {
        let r = try await getCached("/currency/list", key: "currency")
        return (try decode([CurrencyRule]?.self, from: r.data) ?? [], r.cachedAt)
    }

    func aircraftList() async throws -> [AircraftRecord] {
        let r = try await getCached("/aircraft/list", key: "aircraft")
        return try decode([AircraftRecord]?.self, from: r.data) ?? []
    }

    func licenses() async throws -> [License] {
        let r = try await getCached("/licensing/list", key: "licenses")
        return try decode([License]?.self, from: r.data) ?? []
    }

    /// Réglages d'alerte d'expiration des licences (période d'avertissement en jours)
    func licenseWarningPeriod() async throws -> Int {
        struct Settings: Decodable {
            struct Expiration: Decodable { let warningPeriod: Int? }
            let licensesExpiration: Expiration?
        }
        let s = try decode(Settings.self, from: try await send("GET", "/settings/list"))
        let days = s.licensesExpiration?.warningPeriod ?? 0
        return days > 0 ? days : 90          // 90 par défaut, comme l'interface web
    }

    /// Nom du propriétaire du logbook (Réglages › Général › Owner name) ; vide s'il n'est pas renseigné
    func ownerName() async throws -> String {
        struct Settings: Decodable { let ownerName: String? }
        let s = try decode(Settings.self, from: try await send("GET", "/settings/list"))
        return (s.ownerName ?? "").trimmingCharacters(in: .whitespaces)
    }

    /// Nom qui désigne « moi » comme commandant de bord (réglage `self_pic_label`, « Self » par défaut)
    func selfPICLabel() async throws -> String {
        struct Settings: Decodable { let selfPicLabel: String? }
        let s = try decode(Settings.self, from: try await send("GET", "/settings/list"))
        let label = (s.selfPicLabel ?? "").trimmingCharacters(in: .whitespaces)
        return label.isEmpty ? "Self" : label
    }

    // MARK: - Équipage et champs personnalisés (lecture seule)

    func customFields() async throws -> [CustomFieldDefinition] {
        let r = try await getCached("/custom-fields/list", key: "customfields")
        return try decode([CustomFieldDefinition]?.self, from: r.data) ?? []
    }

    func crew(forFlight uuid: String) async throws -> [CrewMember] {
        try decode([CrewMember]?.self, from: try await send("GET", "/person/persons-for-log/" + uuid)) ?? []
    }

    // MARK: - Aéronefs

    /// Liste des aéronefs du logbook. En 4.x, `/aircraft/build-list` régénère d'abord la table des aéronefs, comme la page web ;
    /// cette route n'existe plus en 5.x, où la table est tenue à jour par le serveur : `/aircraft/list` suffit.
    func aircraftBuildList() async throws -> (aircrafts: [AircraftRecord], cachedAt: Date?) {
        let path = format == .v5 ? "/aircraft/list" : "/aircraft/build-list"
        let r = try await getCached(path, key: "aircraftbuild")
        return (try decode([AircraftRecord]?.self, from: r.data) ?? [], r.cachedAt)
    }

    func aircraftTypes() async throws -> [AircraftType] {
        let r = try await getCached("/aircraft/models-categories", key: "aircrafttypes")
        return try decode([AircraftType]?.self, from: r.data) ?? []
    }

    /// Catégories personnalisées d'un aéronef (écriture : réservée aux versions validées)
    func updateAircraft(_ payload: AircraftPayload) async throws {
        _ = try await write("PUT", "/aircraft/update", payload)
    }

    /// Catégories et remplissage automatique d'un type d'aéronef (écriture)
    func updateAircraftType(_ payload: AircraftTypePayload) async throws {
        _ = try await write("PUT", "/aircraft/models-categories", payload)
    }
}


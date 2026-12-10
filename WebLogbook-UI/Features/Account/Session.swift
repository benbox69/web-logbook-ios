import Foundation
import Observation

/// État de connexion au serveur : adresse, compte, jeton (Keychain), reconnexion silencieuse.
@Observable @MainActor
final class Session {
    enum State { case starting, loggedOut, loggedIn }

    private(set) var state: State = .starting
    private(set) var serverURL = ""
    private(set) var username = ""
    private(set) var ownerName = ""
    private(set) var serverVersion = ""
    private(set) var compatibility: ServerCompatibility.Status = .unknown
    private(set) var authRequired = true

    let api = APIClient()

    private enum Key {
        static let server = "server", login = "login", authRequired = "authRequired"
        static let token = "token", password = "password", owner = "ownerName"
    }
    private var defaults: UserDefaults { .standard }

    init() {
        api.reauthenticate = { [weak self] in try await self?.silentRelogin() ?? false }
    }

    // MARK: - Démarrage

    func restore() async {
        serverURL = defaults.string(forKey: Key.server) ?? ""
        username = defaults.string(forKey: Key.login) ?? ""
        ownerName = defaults.string(forKey: Key.owner) ?? ""
        authRequired = defaults.object(forKey: Key.authRequired) as? Bool ?? true

        #if DEBUG
        // Pour les tests en simulateur : -debugServer URL -debugLogin x -debugPassword y
        if let server = defaults.string(forKey: "debugServer") {
            do {
                try await connect(server: server,
                                  login: defaults.string(forKey: "debugLogin") ?? "",
                                  password: defaults.string(forKey: "debugPassword") ?? "")
            } catch {
                print("DEBUG-CONNECT échec vers \(server) : \(error.localizedDescription)")
            }
            if state == .loggedIn { return }
        }
        #endif

        guard let url = APIClient.normalize(serverURL) else { state = .loggedOut; return }
        api.setServer(url)

        if !authRequired {
            state = .loggedIn
        } else if let token = Keychain.get(Key.token) {
            api.token = token
            state = .loggedIn            // un 401 déclenchera la reconnexion silencieuse
        } else if Keychain.get(Key.password) != nil, (try? await silentRelogin()) == true {
            state = .loggedIn
        } else {
            state = .loggedOut
        }
        await refreshServerInfo()
    }

    // MARK: - Connexion

    func connect(server: String, login: String, password: String) async throws {
        guard let url = APIClient.normalize(server) else { throw APIError.invalidURL }
        let previous = api.baseURL
        api.setServer(url)
        do {
            let required = try await api.authRequired()
            if required {
                let result = try await api.login(login: login, password: password)
                api.token = result.token
                Keychain.set(result.token, for: Key.token)
                Keychain.set(password, for: Key.password)
            } else {
                api.token = nil
                Keychain.remove(Key.token)
                Keychain.remove(Key.password)
            }
            authRequired = required
            serverURL = url.absoluteString
            username = login
            defaults.set(serverURL, forKey: Key.server)
            defaults.set(login, forKey: Key.login)
            defaults.set(required, forKey: Key.authRequired)
            state = .loggedIn
            await refreshServerInfo()
        } catch {
            api.setServer(previous)     // on ne garde pas une adresse qui n'a pas marché
            throw error
        }
    }

    func logout() {
        api.cache?.clear()                       // la copie locale des données ne survit pas à la déconnexion
        api.writesAllowed = false
        compatibility = .unknown
        api.token = nil
        Keychain.remove(Key.token)
        Keychain.remove(Key.password)
        ownerName = ""
        defaults.removeObject(forKey: Key.owner)
        state = .loggedOut
    }

    /// Le jeton (24 h) a expiré : on se reconnecte avec le mot de passe du Keychain
    /// Faux si les identifiants ne sont plus valables ; lève l'erreur si le serveur est injoignable ou limite les essais
    /// (une coupure réseau ne doit pas déconnecter l'utilisateur).
    func silentRelogin() async throws -> Bool {
        guard authRequired, let password = Keychain.get(Key.password), !username.isEmpty else { return false }
        let result: APIClient.LoginResult
        do { result = try await api.login(login: username, password: password) }
        catch APIError.invalidCredentials, APIError.unauthorized { return false }
        api.token = result.token
        Keychain.set(result.token, for: Key.token)
        return true
    }

    /// Appelé quand la session est définitivement perdue (mot de passe changé, par ex.)
    func sessionLost() {
        api.token = nil
        Keychain.remove(Key.token)
        state = .loggedOut
    }

    // MARK: - Infos serveur

    /// Lit la version du serveur et ouvre ou ferme l'écriture en conséquence
    func refreshServerInfo() async {
        api.writesAllowed = false
        let version = try? await api.version()
        serverVersion = version ?? ""
        api.format = ServerAPIFormat.forVersion(version)
        compatibility = ServerCompatibility.status(for: version)
        api.writesAllowed = compatibility.allowsWriting
        // nom du propriétaire : réglage du serveur (le « username » du login n'est que l'identifiant)
        if let name = try? await api.ownerName() { ownerName = name; defaults.set(name, forKey: Key.owner) }
    }

    var canWrite: Bool { compatibility.allowsWriting }
    /// Faux : la currency affichée n'est qu'indicative (version de serveur dont le calcul n'est pas reproduit)
    var currencyVerified: Bool { ServerCompatibility.currencyVerified(for: serverVersion) }
    var compatibilityMessage: String? { ServerCompatibility.message(for: compatibility) }
}

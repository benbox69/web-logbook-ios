import Foundation
import LocalAuthentication
import Observation
import SwiftUI

/// Quand verrouiller l'app ; logique pure, testée hors interface.
nonisolated enum AppLockPolicy {
    /// Au retour au premier plan : verrouillé si l'app est restée en arrière-plan au moins `grace` secondes.
    /// Sans date d'arrière-plan connue (premier lancement), on ne verrouille pas ici : le lancement a déjà verrouillé.
    static func shouldLock(backgroundedAt: Date?, now: Date, grace: TimeInterval) -> Bool {
        guard let backgroundedAt else { return false }
        return now.timeIntervalSince(backgroundedAt) >= grace
    }

    static let graceChoices: [(label: String, seconds: TimeInterval)] = [
        (String(localized: "Immédiatement"), 0), (String(localized: "Après 30 s"), 30), (String(localized: "Après 5 min"), 300),
    ]
}

/// Verrouillage de l'app par Face ID / Touch ID, avec le code de l'appareil en secours.
/// Le mot de passe du serveur étant conservé dans le Keychain, ce verrou protège l'accès au logbook.
@Observable @MainActor
final class AppLock {
    private enum Key { static let enabled = "appLock.enabled", grace = "appLock.grace" }

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    private(set) var message: String?
    var graceSeconds: TimeInterval { didSet { UserDefaults.standard.set(graceSeconds, forKey: Key.grace) } }

    private var backgroundedAt: Date?
    private var isAuthenticating = false

    init() {
        let enabled = UserDefaults.standard.bool(forKey: Key.enabled)
        isEnabled = enabled
        isLocked = enabled                                   // verrouillé dès le lancement
        graceSeconds = UserDefaults.standard.object(forKey: Key.grace) as? Double ?? 30
    }

    // MARK: - Capacités

    /// Nom à afficher : « Face ID », « Touch ID » ou « le code de l'appareil »
    var methodName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        default: return String(localized: "le code de l'appareil")
        }
    }

    var isAvailable: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    // MARK: - Authentification

    private func authenticate(reason: String) async -> Bool {
        guard !isAuthenticating else { return false }
        isAuthenticating = true
        defer { isAuthenticating = false }
        let context = LAContext()
        context.localizedCancelTitle = String(localized: "Annuler")
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            message = String(localized: "Aucun code ni Face ID n'est configuré sur cet appareil.")
            return false
        }
        do {
            let ok = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            message = ok ? nil : String(localized: "Authentification refusée.")
            return ok
        } catch {
            message = (error as? LAError)?.code == .userCancel ? nil : error.localizedDescription
            return false
        }
    }

    func unlock() async {
        guard isLocked else { return }
        if await authenticate(reason: String(localized: "Déverrouiller le logbook")) { isLocked = false }
    }

    /// Activer exige de s'authentifier d'abord (sinon on pourrait s'enfermer dehors)
    func enable() async {
        guard await authenticate(reason: String(localized: "Activer le verrouillage de l'app")) else { return }
        isEnabled = true; isLocked = false
        UserDefaults.standard.set(true, forKey: Key.enabled)
    }

    func disable() async {
        guard await authenticate(reason: String(localized: "Désactiver le verrouillage de l'app")) else { return }
        isEnabled = false; isLocked = false
        UserDefaults.standard.set(false, forKey: Key.enabled)
    }

    // MARK: - Cycle de vie

    func scenePhaseChanged(_ phase: ScenePhase, now: Date = Date()) {
        guard isEnabled else { return }
        switch phase {
        case .background:
            if backgroundedAt == nil { backgroundedAt = now }
        case .active:
            if AppLockPolicy.shouldLock(backgroundedAt: backgroundedAt, now: now, grace: graceSeconds) { isLocked = true }
            backgroundedAt = nil
        default:
            break
        }
    }
}

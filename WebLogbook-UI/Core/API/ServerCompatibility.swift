import Foundation

/// Versions du serveur web-logbook pour lesquelles l'app a été testée.
///
/// L'API de web-logbook n'est pas documentée comme stable : chaque mise à jour du serveur
/// peut changer les formats (c'est arrivé entre la 4.x et la 5.0). L'app n'autorise donc
/// l'ÉCRITURE (création, modification, suppression) que sur une version listée ici.
/// Sur toute autre version, elle reste en lecture seule.
///
/// N'ajouter une version ici qu'après avoir vérifié l'API et le calcul de currency sur un serveur de test.
nonisolated enum ServerCompatibility {

    struct ValidatedVersion: Sendable {
        let version: String
        /// Le calcul de currency de l'interface web de cette version est reproduit à l'identique.
        /// Sinon : lecture et écriture sont validées, mais la currency n'est qu'indicative.
        let currencyVerified: Bool
    }

    private static func api(_ v: String) -> ValidatedVersion { ValidatedVersion(version: v, currencyVerified: false) }
    private static func full(_ v: String) -> ValidatedVersion { ValidatedVersion(version: v, currencyVerified: true) }

    /// Par ordre croissant : la dernière est la plus récente testée
    static let validated: [ValidatedVersion] = [
        api("4.0.0"), api("4.0.1"), api("4.1.0"), api("4.1.1"),
        api("4.1.2"), api("4.1.3"), api("4.1.4"), api("4.2.0"),
        api("4.3.0"), api("4.4.0"), api("4.5.0"), api("4.5.1"),
        api("4.6.0"), api("4.6.1"), api("4.7.0"),
        full("4.8.0"), full("4.8.1"), full("4.9.0"), full("4.9.1"), full("4.10.0"),
        // 5.x : durées en minutes et dates AAAA-MM-JJ (ServerAPIFormat.v5)
        full("5.0.0-beta1"), full("5.0.0-beta2"),
        full("5.0.0"),
        full("5.0.2"),
    ]

    /// Branches majeures acceptées en bloc : toute version « 5.… » (5.0.1, 5.1.0, préversions…) est traitée comme validée,
    /// API et currency comprises, sur la foi des tests de la 5.0.0. Les versions listées ci-dessus restent celles réellement testées.
    static let acceptedMajors: Set<Int> = [5]

    /// Version de la branche acceptée en bloc, sans être dans la liste testée
    static func isAcceptedByMajor(_ v: String) -> Bool {
        guard let major = Int(v.prefix { $0.isNumber }), v.dropFirst(String(major).count).hasPrefix(".") else { return false }
        return acceptedMajors.contains(major)
    }

    enum Status: Equatable, Sendable {
        case validated
        case untested(String)     // version lue sur le serveur, pas dans la liste
        case unknown              // version illisible ou pas encore lue

        var allowsWriting: Bool { self == .validated }
    }

    static func status(for version: String?) -> Status {
        guard let version, !version.trimmingCharacters(in: .whitespaces).isEmpty else { return .unknown }
        let v = version.trimmingCharacters(in: .whitespaces)
        return validated.contains { $0.version == v } || isAcceptedByMajor(v) ? .validated : .untested(v)
    }

    static var latestValidated: String { validated.last?.version ?? "—" }

    /// Message affiché à l'utilisateur ; nil si tout va bien
    static func message(for status: Status) -> String? {
        switch status {
        case .validated:
            return nil
        case .untested(let v):
            return String(localized: "Serveur en version \(v), non validée. Lecture seule : la création, la modification et la suppression sont désactivées. Dernière version testée : \(latestValidated).")
        case .unknown:
            return String(localized: "Version du serveur non vérifiée (hors ligne ?). Lecture seule par précaution.")
        }
    }

    /// Le calcul de currency de cette version est-il vérifié ? (faux pour une version inconnue)
    static func currencyVerified(for version: String?) -> Bool {
        guard let v = version?.trimmingCharacters(in: .whitespaces) else { return false }
        if let entry = validated.first(where: { $0.version == v }) { return entry.currencyVerified }
        return isAcceptedByMajor(v)
    }
}


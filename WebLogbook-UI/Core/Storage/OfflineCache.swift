import Foundation
import CryptoKit

/// Copie locale des réponses du serveur (vols, currency, licences, aéronefs) pour consulter le logbook hors réseau.
/// - un dossier par serveur (empreinte de l'adresse) : changer de serveur ne mélange rien ;
/// - fichiers protégés (accessibles seulement appareil déverrouillé) et exclus des sauvegardes ;
/// - supprimé à la déconnexion.
nonisolated struct OfflineCache: Sendable {
    let directory: URL

    init(server: URL, root: URL = OfflineCache.defaultRoot) {
        let digest = SHA256.hash(data: Data(server.absoluteString.utf8))
        let name = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        directory = root.appendingPathComponent(name, isDirectory: true)
    }

    static var defaultRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("OfflineCache", isDirectory: true)
    }

    func write(_ data: Data, key: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.protectionKey: FileProtectionType.complete])
            var dir = directory
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
            try data.write(to: directory.appendingPathComponent(key + ".json"), options: [.atomic, .completeFileProtection])
        } catch {
            #if DEBUG
            print("⚠️ OfflineCache : écriture de « \(key) » impossible : \(error.localizedDescription)")
            #endif
        }
    }

    /// Contenu et date d'enregistrement ; nil si absent
    func read(key: String) -> (data: Data, date: Date)? {
        let url = directory.appendingPathComponent(key + ".json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
        return (data, date)
    }

    func clear() { try? FileManager.default.removeItem(at: directory) }

    static func clearAll(root: URL = OfflineCache.defaultRoot) { try? FileManager.default.removeItem(at: root) }
}

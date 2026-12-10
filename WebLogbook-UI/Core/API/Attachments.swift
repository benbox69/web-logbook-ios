import Foundation

/// Pièce jointe d'un vol (`GET /api/attachment/list/{vol}`) : le contenu n'est téléchargé qu'à l'ouverture.
nonisolated struct AttachmentInfo: Decodable, Identifiable, Hashable, Sendable {
    let uuid: String
    let documentName: String
    let documentSize: Int
    var id: String { uuid }

    enum CodingKeys: String, CodingKey { case uuid, documentName, documentSize }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        uuid = try c.decode(String.self, forKey: .uuid)
        documentName = (try? c.decodeIfPresent(String.self, forKey: .documentName)) ?? ""
        documentSize = (try? c.decodeIfPresent(Int.self, forKey: .documentSize)) ?? 0
    }

    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64(documentSize), countStyle: .file) }
}

/// Fichier téléchargé (pièce jointe ou document de licence)
nonisolated struct DownloadedFile: Sendable {
    let name: String
    let data: Data

    private static let temporaryPrefix = "wl-files-"

    /// Efface les copies temporaires des documents ouverts (certificats médicaux, licences…)
    static func removeTemporaryFiles() {
        let root = FileManager.default.temporaryDirectory
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for url in items where url.lastPathComponent.hasPrefix(temporaryPrefix) { try? FileManager.default.removeItem(at: url) }
    }

    /// Écrit le fichier dans un dossier temporaire propre, avec son vrai nom (l'extension sert à l'aperçu)
    func writeTemporary() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(Self.temporaryPrefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
        let url = dir.appendingPathComponent(["", ".", ".."].contains(safe) ? "document" : safe)
        try data.write(to: url, options: .completeFileProtection)
        return url
    }
}

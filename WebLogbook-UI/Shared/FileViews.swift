import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// Ligne d'un fichier joint : un appui le télécharge puis l'ouvre dans l'aperçu iOS (PDF, images, texte…), avec partage.
struct FileRow: View {
    let name: String
    var detail = ""
    let load: () async throws -> DownloadedFile

    @State private var busy = false
    @State private var url: URL?
    @State private var errorMessage: String?

    private var icon: String {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "jpg", "jpeg", "png", "heic", "gif": "photo"
        case "zip": "doc.zipper"
        case "txt", "csv", "md": "doc.text"
        default: "doc"
        }
    }

    var body: some View {
        Button { Task { await open() } } label: {
            HStack {
                Label(name.isEmpty ? String(localized: "Document") : name, systemImage: icon)
                Spacer()
                if busy { ProgressView() }
                else if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .disabled(busy)
        .quickLookPreview($url)
        .alert("Impossible d'ouvrir le fichier", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func open() async {
        busy = true; defer { busy = false }
        do {
            let file = try await load()
            url = try file.writeTemporary()
        } catch APIError.notFound {
            errorMessage = String(localized: "Le serveur n'a plus ce document.")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Date facultative : un interrupteur « renseignée » puis le sélecteur de date
struct OptionalDateRow: View {
    let title: LocalizedStringKey
    @Binding var date: Date?

    var body: some View {
        Toggle(title, isOn: Binding(get: { date != nil }, set: { date = $0 ? (date ?? Date()) : nil }))
        if let current = date {
            DatePicker(title, selection: Binding(get: { current }, set: { date = $0 }), displayedComponents: .date)
                .environment(\.locale, .current)
        }
    }
}

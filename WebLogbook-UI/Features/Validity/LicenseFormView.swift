import SwiftUI
import UniformTypeIdentifiers

/// Création ou modification d'une licence / qualification, avec document joint facultatif
struct LicenseFormView: View {
    let title: LocalizedStringKey
    private let initial: LicenseDraft
    @State private var draft: LicenseDraft
    @State private var file: DownloadedFile?
    @State private var importing = false
    @State private var saving = false
    @State private var showIssues = false
    @State private var errorMessage: String?
    @State private var confirmDiscard = false
    @FocusState private var categoryFocus: Bool

    @Environment(\.dismiss) private var dismiss
    @Environment(ValidityStore.self) private var validity

    init(title: LocalizedStringKey, draft: LicenseDraft) {
        self.title = title; initial = draft; _draft = State(initialValue: draft)
    }

    private var hasChanges: Bool { draft != initial || file != nil }
    private var categories: [String] {
        var seen = Set<String>(), out: [String] = []
        for c in validity.licenses.map(\.category) where !c.isEmpty && seen.insert(c.lowercased()).inserted { out.append(c) }
        return out.filter { $0.caseInsensitiveCompare(draft.category) != .orderedSame }
    }
    private var currentDocument: String? {
        guard let uuid = draft.uuid else { return nil }
        let name = validity.licenses.first { $0.uuid == uuid }?.documentName ?? ""
        return name.isEmpty ? nil : name
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom (ex. PPL(A), SEP)", text: $draft.name).accessibilityIdentifier("license-name")
                    TextField("Catégorie", text: $draft.category).focused($categoryFocus)
                    if categoryFocus && !categories.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack { ForEach(categories, id: \.self) { c in
                                Button(c) { draft.category = c }.buttonStyle(.bordered).controlSize(.small).buttonBorderShape(.capsule)
                            } }
                        }
                    }
                    TextField("Numéro", text: $draft.number)
                }
                Section("Dates") {
                    OptionalDateRow(title: "Délivrée le", date: $draft.issued)
                    OptionalDateRow(title: "Valable à partir du", date: $draft.validFrom)
                    OptionalDateRow(title: "Valable jusqu'au", date: $draft.validUntil)
                }
                Section("Remarques") { TextField("Remarques", text: $draft.remarks, axis: .vertical).lineLimit(2...6) }
                Section {
                    if let file { Label(file.name, systemImage: "paperclip") }
                    else if let name = currentDocument { Label(name, systemImage: "doc") }
                    Button(file == nil && currentDocument == nil ? "Joindre un document" : "Remplacer le document") { importing = true }
                } header: { Text("Document") } footer: {
                    Text("PDF ou image, 10 Mo maximum. Sans nouveau document, celui déjà joint est conservé.")
                }
                if showIssues, !draft.validate().isEmpty {
                    Section("À corriger") {
                        ForEach(draft.validate(), id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { hasChanges ? (confirmDiscard = true) : dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button("Enregistrer") { Task { await save() } }.bold() }
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Abandonner", role: .destructive) { dismiss() }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .image, .plainText, .data]) { result in
                switch result {
                case .success(let url): pick(url)
                case .failure(let error): errorMessage = error.localizedDescription
                }
            }
            .alert("Enregistrement impossible", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
        }
    }

    private func pick(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { errorMessage = String(localized: "Fichier illisible."); return }
        guard data.count <= 10_000_000 else { errorMessage = String(localized: "Le fichier dépasse 10 Mo."); return }
        file = DownloadedFile(name: url.lastPathComponent, data: data)
    }

    private func save() async {
        guard draft.validate().isEmpty else { showIssues = true; return }
        saving = true; defer { saving = false }
        do { try await validity.save(license: draft, file: file); dismiss() }
        catch { errorMessage = error.localizedDescription }
    }
}

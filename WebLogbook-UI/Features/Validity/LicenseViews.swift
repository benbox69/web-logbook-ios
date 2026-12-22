import SwiftUI

struct LicenseRow: View {
    @Environment(ValidityStore.self) private var validity
    let license: License

    var body: some View {
        let expiry = license.expiry()
        let level = license.level(warningDays: validity.warningDays)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(license.name).font(.headline)
                Spacer()
                if level == .expired { Image(systemName: "xmark.octagon.fill").foregroundStyle(.red) }
                else if level == .warning { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            if !license.category.isEmpty || !license.number.isEmpty {
                Text([license.category, license.number].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let expiry {
                Text(expiry.isExpired ? "Expirée le \(FlightDate.display(license.validUntil))" : "Valable jusqu'au \(FlightDate.display(license.validUntil)) · \(expiry.text)")
                    .font(.caption)
                    .foregroundStyle(level == .expired ? .red : (level == .warning ? .orange : .secondary))
            } else {
                Text("Sans date de fin").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct LicenseDetailView: View {
    @Environment(ValidityStore.self) private var validity
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var editing: FormBox?
    @State private var confirmDelete = false
    @State private var deleteError: String?
    let licenseID: String

    var body: some View {
        if let license = validity.licenses.first(where: { $0.uuid == licenseID }) {
            PageList {
                Section {
                    LabeledContent("Catégorie", value: license.category)
                    LabeledContent("Numéro", value: license.number)
                }
                Section("Dates") {
                    if !license.issued.isEmpty { LabeledContent("Délivrée le", value: FlightDate.display(license.issued)) }
                    if !license.validFrom.isEmpty { LabeledContent("Valable à partir du", value: FlightDate.display(license.validFrom)) }
                    if !license.validUntil.isEmpty { LabeledContent("Valable jusqu'au", value: FlightDate.display(license.validUntil)) }
                    if let e = license.expiry() {
                        LabeledContent("Temps restant", value: e.text)
                            .foregroundStyle(license.level(warningDays: validity.warningDays) == .expired ? .red : .primary)
                    }
                }
                if !license.remarks.isEmpty { Section("Remarques") { Text(license.remarks) } }
                if !license.documentName.isEmpty {
                    Section("Document") {
                        FileRow(name: license.documentName, detail: "") { try await validity.licenseFile(license.uuid) }
                            .disabled(validity.isOffline)
                    }
                }
            }
            .navigationTitle(license.name)
            .navigationBarTitleDisplayMode(.inline)
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = FormBox(draft: LicenseDraft(editing: license)) } label: { Label("Modifier", systemImage: "pencil") }
                        if !license.documentName.isEmpty {
                            Button(role: .destructive) {
                                Task { do { try await validity.removeDocument(ofLicense: license.uuid) } catch { deleteError = error.localizedDescription } }
                            } label: { Label("Retirer le document", systemImage: "doc.badge.minus") }
                        }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .disabled(!session.canWrite || validity.isOffline)
                }
            }
            .sheet(item: $editing) { box in
                LicenseFormView(title: "Modifier la licence", draft: box.draft)
            }
            .confirmationDialog("Supprimer cette licence ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    Task {
                        do { try await validity.delete(license: license.uuid); dismiss() }
                        catch { deleteError = error.localizedDescription }
                    }
                }
            }
            .alert("Suppression impossible", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(deleteError ?? "") }
        } else {
            ContentUnavailableView("Licence introuvable", systemImage: "questionmark.circle")
        }
    }
}

/// Enveloppe identifiable pour présenter le formulaire en feuille
private struct FormBox: Identifiable { let id = UUID(); let draft: LicenseDraft }

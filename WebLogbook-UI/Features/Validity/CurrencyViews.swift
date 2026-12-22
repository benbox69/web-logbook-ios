import SwiftUI

struct CurrencyRow: View {
    @Environment(ValidityStore.self) private var validity
    let item: ValidityStore.CurrencyItem

    private var rule: CurrencyRule { item.rule }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(rule.name).font(.headline)
                Spacer()
                Image(systemName: item.level.icon).foregroundStyle(item.level.color)
            }
            Text("\(CurrencyLabels.metric(rule.metric)) \(rule.comparison) \(CurrencyLabels.value(rule.targetValue, metric: rule.metric)) · \(CurrencyLabels.timeFrame(rule.timeFrame))")
                .font(.caption).foregroundStyle(.secondary)
            ProgressView(value: min(1, max(0, item.percent / 100))).tint(item.level.color)
            HStack {
                Text("\(CurrencyLabels.value(item.evaluation?.current ?? 0, metric: rule.metric)) (\(percentText))")
                    .font(.caption).monospacedDigit()
                Spacer()
                ExpiryText(item: item)
            }
        }
        .padding(.vertical, 3)
    }

    private var percentText: String {
        item.percent >= 500 ? "500+ %" : "\(Int(item.percent.rounded())) %"
    }
}

/// « Jusqu'au 12/12/2026 · 41 jours » (orange sous 30 jours, rouge si dépassée), ou « — »
struct ExpiryText: View {
    @Environment(ValidityStore.self) private var validity
    let item: ValidityStore.CurrencyItem

    var body: some View {
        if let date = item.expiry, let info = validity.expiryInfo(item) {
            let color: Color = info.isExpired ? .red : (info.diffDays < 30 ? .orange : .secondary)
            Text(info.isExpired ? "Expirée le \(CurrencyLabels.date(date))" : "Jusqu'au \(CurrencyLabels.date(date)) · \(info.text)")
                .font(.caption).foregroundStyle(color)
        } else {
            Text("—").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct CurrencyDetailView: View {
    @Environment(FlightStore.self) private var store
    @Environment(ValidityStore.self) private var validity
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var editing: FormBox?
    @State private var confirmDelete = false
    @State private var deleteError: String?
    let ruleID: String

    var body: some View {
        if let item = validity.currencyItems(flights: store.flights).first(where: { $0.rule.uuid == ruleID }) {
            let rule = item.rule
            PageList {
                Section {
                    HStack {
                        Image(systemName: item.level.icon).font(.title).foregroundStyle(item.level.color)
                        VStack(alignment: .leading) {
                            Text(item.evaluation?.meetsRequirement == true ? "Règle respectée" : "Règle non respectée")
                                .font(.headline)
                            Text("\(CurrencyLabels.value(item.evaluation?.current ?? 0, metric: rule.metric)) sur \(CurrencyLabels.value(rule.targetValue, metric: rule.metric))")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    ProgressView(value: min(1, max(0, item.percent / 100))).tint(item.level.color)
                }

                Section("Règle") {
                    LabeledContent("Métrique", value: CurrencyLabels.metric(rule.metric))
                    LabeledContent("Condition", value: "\(rule.comparison) \(CurrencyLabels.value(rule.targetValue, metric: rule.metric))")
                    LabeledContent("Période", value: CurrencyLabels.timeFrame(rule.timeFrame))
                    if !rule.filters.isEmpty { LabeledContent("Catégories", value: rule.filters) }
                }

                if let subs = item.evaluation?.subResults, !subs.isEmpty {
                    Section {
                        ForEach(Array(subs.enumerated()), id: \.offset) { _, sub in
                            HStack {
                                Image(systemName: sub.meetsRequirement ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .foregroundStyle(sub.meetsRequirement ? Theme.success : Theme.danger)
                                VStack(alignment: .leading) {
                                    Text("\(CurrencyLabels.metric(sub.metric)) \(sub.comparison) \(CurrencyLabels.value(sub.targetValue, metric: sub.metric))")
                                    Text("\(CurrencyLabels.value(sub.current, metric: sub.metric)) (\(Int(sub.percent.rounded())) %)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        Text("Conditions liées")
                    } footer: {
                        Text("Elles ne comptent que les vols où la métrique principale est supérieure à 0.")
                    }
                }

                Section("Échéance") {
                    ExpiryText(item: item)
                }
            }
            .navigationTitle(rule.name)
            .navigationBarTitleDisplayMode(.inline)
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { editing = FormBox(draft: CurrencyDraft(editing: rule)) } label: { Label("Modifier", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Supprimer", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis.circle") }
                    .disabled(!session.canWrite || validity.isOffline)
                }
            }
            .sheet(item: $editing) { box in
                CurrencyFormView(title: "Modifier la règle", draft: box.draft)
            }
            .confirmationDialog("Supprimer cette règle ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    Task {
                        do { try await validity.delete(currency: rule.uuid); dismiss() }
                        catch { deleteError = error.localizedDescription }
                    }
                }
            }
            .alert("Suppression impossible", isPresented: Binding(get: { deleteError != nil }, set: { if !$0 { deleteError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(deleteError ?? "") }
        } else {
            ContentUnavailableView("Règle introuvable", systemImage: "questionmark.circle")
        }
    }
}

/// Enveloppe identifiable pour présenter le formulaire en feuille
private struct FormBox: Identifiable { let id = UUID(); let draft: CurrencyDraft }

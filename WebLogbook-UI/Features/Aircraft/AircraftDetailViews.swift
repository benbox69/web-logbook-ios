import SwiftUI

// MARK: - Détail d'un aéronef

struct AircraftDetailView: View {
    @Environment(FlightStore.self) private var store
    @Environment(AircraftStore.self) private var aircraftStore
    @Environment(Session.self) private var session
    let reg: String
    @State private var editing = false

    private var canEdit: Bool { session.canWrite && !aircraftStore.isOffline }

    var body: some View {
        if let aircraft = aircraftStore.aircraft(reg: reg) {
            let usage = AircraftUsage.byRegistration(store.flights)[reg] ?? AircraftUsage()
            let recent = store.flights.filter { $0.aircraft.reg == reg }.prefix(8)
            PageList {
                Section {
                    LabeledContent("Type", value: aircraft.model.isEmpty ? "—" : aircraft.model)
                    LabeledContent("Catégories", value: CategoryList.split(aircraft.category).joined(separator: ", ").nonEmpty ?? "—")
                }
                Section("Utilisation") {
                    LabeledContent("Vols", value: "\(usage.flights)")
                    LabeledContent("Heures de vol", value: Duration.display(usage.minutes))
                    if usage.flights > 0 { LabeledContent("Durée moyenne", value: Duration.display(usage.minutes / usage.flights)) }
                    LabeledContent("Atterrissages", value: String(localized: "\(usage.dayLandings) jour · \(usage.nightLandings) nuit"))
                    if usage.distance > 0 { LabeledContent("Distance", value: "\(Int(usage.distance.rounded())) NM") }
                    if let first = usage.first { LabeledContent("Premier vol", value: first.shortText) }
                    if let last = usage.last { LabeledContent("Dernier vol", value: last.shortText) }
                }
                Section("Catégories") {
                    LabeledContent("Du type \(aircraft.model)", value: CategoryList.split(aircraft.modelCategory).joined(separator: ", ").nonEmpty ?? "—")
                    LabeledContent("Propres à cet aéronef", value: CategoryList.split(aircraft.customCategory).joined(separator: ", ").nonEmpty ?? "—")
                }
                if !recent.isEmpty {
                    Section("Derniers vols") {
                        ForEach(Array(recent)) { f in
                            NavigationLink(value: FlightRoute(id: f.uuid)) { FlightRow(flight: f) }.desktopRowLink()
                        }
                    }
                    .desktopSection(.tiles)
                }
            }
            .navigationTitle(aircraft.reg)
            .navigationBarTitleDisplayMode(.inline)
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = true } label: { Image(systemName: "pencil") }
                        .disabled(!canEdit).accessibilityLabel("Modifier les catégories")
                }
            }
            .sheet(isPresented: $editing) { EditAircraftSheet(aircraft: aircraft) }
        } else {
            ContentUnavailableView("Aéronef introuvable", systemImage: "airplane.slash")
        }
    }
}

// MARK: - Détail d'un type

struct AircraftTypeDetailView: View {
    @Environment(FlightStore.self) private var store
    @Environment(AircraftStore.self) private var aircraftStore
    @Environment(Session.self) private var session
    let model: String
    @State private var editing = false

    var body: some View {
        if let type = aircraftStore.type(model: model) {
            let usage = AircraftUsage.byRegistration(store.flights)
            let members = aircraftStore.aircrafts.filter { $0.model == model }
            PageList {
                Section("Catégories") {
                    if type.categories.isEmpty { Text("Aucune").foregroundStyle(.secondary) }
                    ForEach(type.categories, id: \.self) { Text($0) }
                }
                Section {
                    if type.autoFill.any {
                        ForEach(type.autoFill.labels, id: \.self) { Label($0, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success) }
                    } else {
                        Text("Aucun").foregroundStyle(.secondary)
                    }
                } header: { Text("Temps remplis automatiquement") } footer: {
                    Text("Réglage du serveur : ces temps reprennent la durée du vol dans l'interface web.")
                }
                Section("Aéronefs de ce type") {
                    ForEach(members) { a in
                        NavigationLink(value: AircraftRoute.aircraft(a.reg)) {
                            LabeledContent(a.reg, value: Duration.display(usage[a.reg]?.minutes ?? 0))
                        }
                        .desktopRowLink()
                    }
                }
                .desktopSection(.tiles)
            }
            .navigationTitle(type.model)
            .navigationBarTitleDisplayMode(.inline)
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = true } label: { Image(systemName: "pencil") }
                        .disabled(!session.canWrite || aircraftStore.isOffline).accessibilityLabel("Modifier le type")
                }
            }
            .sheet(isPresented: $editing) { EditTypeSheet(type: type) }
        } else {
            ContentUnavailableView("Type introuvable", systemImage: "airplane.slash")
        }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

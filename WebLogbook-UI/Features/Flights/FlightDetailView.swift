import SwiftUI
import MapKit

struct FlightDetailView: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session
    @Environment(AirportStore.self) private var airports
    @State private var showMap = false
    @Environment(\.dismiss) private var dismiss
    @State private var currentID: String
    @State private var formRequest: FormRequest?
    @State private var confirmDelete = false
    @State private var deleteError: String?
    @State private var crew: [CrewMember] = []
    @State private var attachments: [AttachmentInfo] = []

    init(flightID: String) { _currentID = State(initialValue: flightID) }

    private var flight: Flight? { store.flight(id: currentID) }

    var body: some View {
        Group {
            if let flight {
                content(flight)
            } else {
                ContentUnavailableView("Vol introuvable", systemImage: "airplane.slash")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .themedPage()
        .task(id: currentID) {
            if let f = flight { await airports.resolve([f.departure.place, f.arrival.place]) }
            crew = await store.crew(for: currentID)
            attachments = await store.attachments(for: currentID)
            if store.customFieldDefinitions.isEmpty { await store.loadCustomFields() }
        }
        .navigationTitle(flight.map { String(localized: "Vol n° \($0.recordNumber)") } ?? String(localized: "Vol"))
        .sheet(isPresented: $showMap) {
            if let f = flight {
                NavigationStack {
                    routeMap(f, interactive: true)
                        .ignoresSafeArea(edges: .bottom)
                        .navigationTitle(routeTitle(f))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { showMap = false } } }
                }
            }
        }
        .toolbar {
            if let flight {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // « précédent » = plus ancien, « suivant » = plus récent (ordre du serveur)
                    Button { move(to: flight.prevUuid) } label: { Image(systemName: "chevron.left") }
                        .disabled(store.flight(id: flight.prevUuid) == nil)
                        .accessibilityLabel("Vol précédent")
                    Button { move(to: flight.nextUuid) } label: { Image(systemName: "chevron.right") }
                        .disabled(store.flight(id: flight.nextUuid) == nil)
                        .accessibilityLabel("Vol suivant")
                    actionsMenu(flight)
                }
            }
        }
    }

    /// Actions d'écriture : désactivées tant que la version du serveur n'est pas validée
    private func actionsMenu(_ f: Flight) -> some View {
        Menu {
            Button { formRequest = FormRequest(title: "Modifier le vol", draft: FlightDraft(editing: f)) }
                label: { Label("Modifier", systemImage: "pencil") }
            Button { formRequest = FormRequest(title: "Dupliquer le vol", draft: .duplicate(of: f)) }
                label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
            if !f.isSimulator {
                Button { formRequest = FormRequest(title: "Vol retour", draft: .returnFlight(of: f)) }
                    label: { Label("Vol retour", systemImage: "arrow.uturn.backward") }
            }
            Divider()
            Button(role: .destructive) { confirmDelete = true }
                label: { Label("Supprimer", systemImage: "trash") }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .disabled(!session.canWrite || store.isOffline)
        .accessibilityLabel("Actions sur le vol")
        .sheet(item: $formRequest) { FlightFormView(title: $0.title, draft: $0.draft) }
        .confirmationDialog("Supprimer ce vol ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { Task { await delete(f) } }
        } message: {
            Text("\(f.route), \(f.dateValue?.shortText ?? f.date). Cette action est définitive.")
        }
        .alert("Suppression impossible", isPresented: Binding(get: { deleteError != nil },
                                                              set: { if !$0 { deleteError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(deleteError ?? "") }
    }

    private func delete(_ f: Flight) async {
        do {
            try await store.delete(uuid: f.uuid)
            dismiss()
        } catch {
            deleteError = error.localizedDescription
        }
    }

    private func move(to id: String) {
        guard store.flight(id: id) != nil else { return }
        currentID = id
    }

    // MARK: - Contenu

    @ViewBuilder private func content(_ f: Flight) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(routeTitle(f)).font(.title2.bold())
                    Text(f.dateValue?.formatted(.dateTime.weekday(.wide).day().month(.wide).year().locale(.current)).firstUppercased ?? f.date)
                        .foregroundStyle(.secondary)
                    Text(Duration.display(f.totalMinutes)).font(.largeTitle.bold()).padding(.top, 2)
                }
                .padding(.vertical, 4)
            }

            if f.isSimulator {
                Section("Simulateur") {
                    row("Type", f.sim.type)
                    row("Durée", minutes: Duration.minutes(from: f.sim.time))
                }
            } else {
                Section("Itinéraire") {
                    row("Départ", join(withFlag(f.departure.place), TimeOfDay.display(f.departure.time)))
                    row("Arrivée", join(withFlag(f.arrival.place), TimeOfDay.display(f.arrival.time)))
                    if f.distance > 0 { row("Distance", "\(Int(f.distance.rounded())) NM") }
                }
                if routeCoordinates(f) != nil {
                    Section("Carte") { routeMap(f).onTapGesture { showMap = true } }
                }
                Section("Aéronef") {
                    row("Type", f.aircraft.model)
                    row("Immatriculation", f.aircraft.reg)
                }
            }

            let times = timeRows(f)
            if !times.isEmpty {
                Section("Temps de vol") {
                    ForEach(times, id: \.0) { LabeledContent($0.0, value: $0.1) }
                }
            }

            Section("Atterrissages") {
                LabeledContent("Jour", value: "\(f.landings.day)")
                LabeledContent("Nuit", value: "\(f.landings.night)")
            }

            if !f.picName.isEmpty { Section("Commandant de bord") { Text(f.picName) } }
            if !attachments.isEmpty {
                Section("Pièces jointes") {
                    ForEach(attachments) { a in
                        FileRow(name: a.documentName, detail: a.documentSize > 0 ? a.sizeText : "") { try await store.attachmentFile(a.uuid) }
                    }
                }
            }
            if !crew.isEmpty {
                Section("Équipage et passagers") {
                    ForEach(crew) { member in
                        LabeledContent(member.fullName, value: member.role)
                    }
                }
            }
            let custom = f.filledCustomFields(store.customFieldDefinitions)
            if !custom.isEmpty {
                Section("Champs personnalisés") {
                    ForEach(custom, id: \.name) { LabeledContent($0.name, value: $0.value) }
                }
            }
            if !f.remarks.isEmpty { Section("Remarques") { Text(f.remarks) } }
            if !f.tagList.isEmpty {
                Section("Tags") {
                    Text(f.tagList.joined(separator: "  ·  "))
                }
            }

            Section("Informations") {
                LabeledContent("Numéro d'enregistrement", value: "\(f.recordNumber)")
                LabeledContent("Pièces jointes", value: "\(f.attachmentsCount)")
                LabeledContent("Trace GPS", value: f.hasTrack > 0 ? String(localized: "Oui") : String(localized: "Non"))
            }
        }
    }

    /// Lignes de temps non nulles, dans l'ordre du logbook
    private func timeRows(_ f: Flight) -> [(String, String)] {
        let all: [(String, String)] = [
            (String(localized: "Total"), f.time.total), (String(localized: "Monomoteur (SE)"), f.time.se), (String(localized: "Multimoteur (ME)"), f.time.me),
            ("MCC", f.time.mcc), (String(localized: "Nuit"), f.time.night), ("IFR", f.time.ifr), ("PIC", f.time.pic),
            (String(localized: "Co-pilote"), f.time.coPilot), (String(localized: "Double commande"), f.time.dual),
            (String(localized: "Instructeur"), f.time.instructor), (String(localized: "Navigation"), f.time.crossCountry),
        ]
        return all.compactMap { label, raw in
            let m = Duration.minutes(from: raw)
            return m > 0 ? (label, Duration.display(m)) : nil
        }
    }

    private func withFlag(_ code: String) -> String {
        let flag = airports.flag(code)
        return flag.isEmpty || code.isEmpty ? code : flag + " " + code
    }

    private func routeTitle(_ f: Flight) -> String {
        f.isSimulator ? f.route : withFlag(f.departure.place) + " → " + withFlag(f.arrival.place)
    }

    private func routeCoordinates(_ f: Flight) -> (CLLocationCoordinate2D, CLLocationCoordinate2D)? {
        guard !f.isSimulator, let a = airports.coordinate(f.departure.place), let b = airports.coordinate(f.arrival.place) else { return nil }
        return (a, b)
    }

    /// Petite carte du trajet (aperçu) ; un appui l'ouvre en grand
    @ViewBuilder private func routeMap(_ f: Flight, interactive: Bool = false) -> some View {
        if let (a, b) = routeCoordinates(f) {
            Map(initialPosition: .rect(Self.mapRect(a, b)), interactionModes: interactive ? .all : []) {
                MapPolyline(coordinates: [a, b], contourStyle: .geodesic).stroke(.blue, lineWidth: 3)
                Marker(withFlag(f.departure.place), systemImage: "airplane.departure", coordinate: a).tint(.green)
                Marker(withFlag(f.arrival.place), systemImage: "airplane.arrival", coordinate: b).tint(.red)
            }
            .mapStyle(.standard(elevation: .flat))
            .frame(height: interactive ? nil : 200)
            .clipShape(RoundedRectangle(cornerRadius: interactive ? 0 : 10))
            .listRowInsets(EdgeInsets())
            .accessibilityIdentifier("route-map")
        }
    }

    /// Cadre qui contient les deux aéroports avec une marge
    private static func mapRect(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> MKMapRect {
        let p1 = MKMapPoint(a), p2 = MKMapPoint(b)
        let rect = MKMapRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p1.x - p2.x), height: abs(p1.y - p2.y))
        let pad = max(rect.width, rect.height, 20_000) * 0.35
        return rect.insetBy(dx: -pad, dy: -pad)
    }

    private func join(_ place: String, _ time: String) -> String {
        [place, time].filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    @ViewBuilder private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(label, value: value) }
    }

    @ViewBuilder private func row(_ label: LocalizedStringKey, minutes: Int) -> some View {
        if minutes > 0 { LabeledContent(label, value: Duration.display(minutes)) }
    }
}

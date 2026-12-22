import SwiftUI

/// Demande d'ouverture du formulaire (création, modification, duplication, vol retour)
struct FormRequest: Identifiable {
    let id = UUID()
    let title: LocalizedStringKey
    let draft: FlightDraft
}

struct FlightFormView: View {
    let title: LocalizedStringKey
    private let initial: FlightDraft
    /// Clé de la nuit à l'ouverture : pour un vol existant, la nuit enregistrée n'est recalculée que si la clé change
    private let initialNightKey: String?

    @State private var draft: FlightDraft
    @State private var invalid: Set<String> = []        // champs dont la saisie est illisible
    @State private var saving = false
    @State private var showIssues = false
    @State private var errorMessage: String?
    @State private var nightBusy = false
    @State private var nightMessage: String?
    @State private var nightIsAutomatic = false
    @State private var confirmDiscard = false
    @State private var showMoreTimes: Bool
    @FocusState private var focus: Field?

    private enum Field { case dep, arr, reg, model, pic, simType, tags }

    @Environment(\.dismiss) private var dismiss
    @Environment(FlightStore.self) private var store
    @Environment(AirportStore.self) private var airports
    @Environment(AircraftStore.self) private var aircraftStore

    init(title: LocalizedStringKey, draft: FlightDraft) {
        self.title = title
        self.initial = draft
        self.initialNightKey = draft.nightInputKey
        _draft = State(initialValue: draft)
        _showMoreTimes = State(initialValue:
            [draft.me, draft.mcc, draft.ifr, draft.coPilot, draft.dual, draft.instructor].contains { $0 > 0 })
    }

    private var hasChanges: Bool { draft != initial }
    private var depCode: String { draft.departurePlace.trimmingCharacters(in: .whitespaces).uppercased() }
    private var arrCode: String { draft.arrivalPlace.trimmingCharacters(in: .whitespaces).uppercased() }

    // MARK: - Corps

    private var formBody: some View {
        Form {
                Section {
                    Picker("Type", selection: $draft.kind) {
                        ForEach(FlightDraft.Kind.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    DatePicker("Date", selection: $draft.date, displayedComponents: .date)
                        .environment(\.locale, .current)
                }

                if draft.kind == .aircraft {
                    placeSection("Départ", place: $draft.departurePlace, code: depCode, field: .dep,
                                 time: Binding(get: { draft.departureTime },
                                               set: { draft.departureTime = $0; draft.timesChanged() }),
                                 timeKey: "dep")
                    placeSection("Arrivée", place: $draft.arrivalPlace, code: arrCode, field: .arr,
                                 time: Binding(get: { draft.arrivalTime },
                                               set: { draft.arrivalTime = $0; draft.timesChanged() }),
                                 timeKey: "arr")
                    aircraftSection
                    timesSection
                    landingsSection
                    picSection
                } else {
                    simulatorSection
                }

                Section("Remarques") {
                    TextField("Remarques", text: $draft.remarks, axis: .vertical).lineLimit(2...6)
                }
                Section("Tags") {
                    TextField("tag1, tag2", text: $draft.tags)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .focused($focus, equals: .tags)
                    if focus == .tags && !store.knownTags.isEmpty {
                        ChipRow(options: store.knownTags.filter { !draft.tags.contains($0) }) { addTag($0) }
                    }
                }

                if showIssues, !draft.validate().isEmpty {
                    Section("À corriger") {
                        ForEach(draft.validate(), id: \.self) {
                            Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        }
                    }
                }
            }
    }

    var body: some View {
        NavigationStack {
            formBody
                .navigationTitle(title)
                .task { await store.loadSelfPICLabel(); refreshAutoFill() }
            .themedPage()
            .navigationBarTitleDisplayMode(.inline)
            .desktopSheetSize()
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { hasChanges ? (confirmDiscard = true) : dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else {
                        Button("Enregistrer") { Task { await save() } }.bold()
                    }
                }
            }
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Abandonner les modifications ?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Abandonner", role: .destructive) { dismiss() }
            }
            .alert("Enregistrement impossible", isPresented: Binding(get: { errorMessage != nil },
                                                                     set: { if !$0 { errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(errorMessage ?? "") }
            // coordonnées des aéroports saisis (indication + calcul de nuit), après une courte pause de frappe
            .task(id: depCode + "|" + arrCode) {
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                await airports.resolve([depCode, arrCode])
            }
            // nuit automatique : dès que date, aéroports (connus du serveur) et heures sont renseignés, sauf saisie manuelle
            .task(id: autoNightID) {
                guard let key = draft.nightInputKey, canComputeNight, !draft.nightManual,
                      draft.isNew || key != initialNightKey else { return }      // vol existant : on garde la nuit enregistrée
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                await computeNight(automatic: true)
            }
            .onChange(of: draft.reg) { _, _ in registrationChanged() }
            .onChange(of: draft.model) { _, _ in refreshAutoFill() }
            .onChange(of: draft.picName) { _, _ in refreshAutoFill() }
            .onChange(of: aircraftStore.types) { _, _ in refreshAutoFill() }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private func placeSection(_ title: LocalizedStringKey, place: Binding<String>, code: String, field: Field,
                              time: Binding<String>, timeKey: String) -> some View {
        Section(title) {
            TextField("Aéroport (OACI)", text: place)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($focus, equals: field)
                .accessibilityIdentifier("place-\(timeKey)")
            if focus == field {
                ChipRow(options: placeSuggestions(for: code)) { place.wrappedValue = $0 }
            }
            AirportHint(code: code)
            TimeField(title: "Heure (UTC)", value: time, invalid: $invalid, key: timeKey)
        }
    }

    private func placeSuggestions(for typed: String) -> [String] {
        let all = store.knownPlaces
        let matches = typed.isEmpty ? all : all.filter { $0.hasPrefix(typed) && $0 != typed }
        return Array(matches.prefix(8))
    }

    private var aircraftSection: some View {
        Section("Aéronef") {
            TextField("Immatriculation", text: $draft.reg)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($focus, equals: .reg)
                .accessibilityIdentifier("field-reg")
            TextField("Type (ex. C172)", text: Binding(get: { draft.model }, set: { draft.modelTyped($0) }))
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                .focused($focus, equals: .model)
                .accessibilityIdentifier("field-model")
            if !store.knownAircraft.isEmpty {
                Menu {
                    ForEach(store.knownAircraft.prefix(15)) { a in
                        Button("\(a.reg) — \(a.model)") {
                            draft.modelManual = false
                            draft.reg = a.reg
                            registrationChanged()
                        }
                    }
                } label: { Label("Aéronefs récents", systemImage: "clock.arrow.circlepath") }
            }
        }
    }

    private var canComputeNight: Bool {
        !draft.departureTime.isEmpty && !draft.arrivalTime.isEmpty
            && airports.coordinate(depCode) != nil && airports.coordinate(arrCode) != nil
    }

    private var timesSection: some View {
        Section {
            DurationField(title: "Total", minutes: Binding(get: { draft.total }, set: { draft.setTotal($0) }),
                          invalid: $invalid, key: "total", onUserEdit: { draft.autoTotal = false })
            DurationField(title: "Monomoteur", minutes: Binding(get: { draft.se }, set: { draft.se = $0 }),
                          invalid: $invalid, key: "se", onUserEdit: { draft.markEdited(.se) })
            DurationField(title: "Commandant de bord", minutes: Binding(get: { draft.pic }, set: { draft.pic = $0 }),
                          invalid: $invalid, key: "pic", onUserEdit: { draft.markEdited(.pic) })
            DurationField(title: "Nuit", minutes: $draft.night, invalid: $invalid, key: "night",
                          onUserEdit: { draft.nightManual = true; nightIsAutomatic = false })
            Button {
                Task { await computeNight() }
            } label: {
                HStack {
                    if nightBusy { ProgressView() } else { Image(systemName: "moon.stars") }
                    Text(draft.nightManual ? "Recalculer la nuit (remplace ma saisie)" : "Recalculer la nuit")
                }
            }
            .disabled(!canComputeNight || nightBusy)

            DisclosureGroup("Autres temps", isExpanded: $showMoreTimes) {
                DurationField(title: "Multimoteur", minutes: $draft.me, invalid: $invalid, key: "me", onUserEdit: { draft.markEdited(.me) })
                DurationField(title: "MCC", minutes: $draft.mcc, invalid: $invalid, key: "mcc", onUserEdit: { draft.markEdited(.mcc) })
                DurationField(title: "IFR", minutes: $draft.ifr, invalid: $invalid, key: "ifr", onUserEdit: { draft.markEdited(.ifr) })
                DurationField(title: "Co-pilote", minutes: $draft.coPilot, invalid: $invalid, key: "cop", onUserEdit: { draft.markEdited(.coPilot) })
                DurationField(title: "Double commande", minutes: $draft.dual, invalid: $invalid, key: "dual", onUserEdit: { draft.markEdited(.dual) })
                DurationField(title: "Instructeur", minutes: $draft.instructor, invalid: $invalid, key: "instr", onUserEdit: { draft.markEdited(.instructor) })
            }
        } header: {
            Text("Temps de vol")
        } footer: {
            Text(timesFooter)
        }
    }

    private var timesFooter: String {
        if draft.isNew, !draft.autoFillKinds.isEmpty, !nightBusy, nightMessage == nil {
            return String(localized: "Remplis automatiquement avec la durée totale : \(autoFillNames). Modifiez-les à la main si besoin.")
        }
        if nightBusy { return String(localized: "Calcul de la nuit par le serveur…") }
        if let nightMessage { return nightMessage }
        if nightIsAutomatic && !draft.nightManual { return String(localized: "Nuit calculée automatiquement par le serveur (crépuscule civil). Modifiez-la à la main si besoin.") }
        if draft.nightManual && canComputeNight { return String(localized: "Nuit saisie à la main : le calcul automatique est suspendu.") }
        if !canComputeNight {
            if airports.unknown.contains(depCode) || airports.unknown.contains(arrCode) {
                return String(localized: "Un aéroport est inconnu du serveur : la nuit et la distance ne peuvent pas être calculées (saisissez la nuit à la main).")
            }
            return String(localized: "Saisie : 1:05, 1.5 ou 2 (heures). La nuit se calcule quand les heures et les deux aéroports sont connus.")
        }
        return String(localized: "Saisie : 1:05, 1.5 ou 2 (heures).")
    }

    private var autoFillNames: String {
        let names: [FlightDraft.TimeKind: String] = [.se: String(localized: "monomoteur"), .me: String(localized: "multimoteur"), .mcc: "MCC", .ifr: "IFR",
            .pic: String(localized: "commandant de bord"), .coPilot: String(localized: "co-pilote"), .dual: String(localized: "double commande"), .instructor: String(localized: "instructeur")]
        return FlightDraft.TimeKind.allCases.filter { draft.autoFillKinds.contains($0) }.compactMap { names[$0] }.joined(separator: ", ")
    }

    private var landingsSection: some View {
        Section("Atterrissages") {
            Stepper("Jour : \(draft.dayLandings)", value: $draft.dayLandings, in: 0...99)
            Stepper("Nuit : \(draft.nightLandings)", value: $draft.nightLandings, in: 0...99)
        }
    }

    private var picSection: some View {
        Section("Commandant de bord") {
            TextField("Nom du PIC", text: Binding(get: { draft.picName }, set: { draft.picNameTyped($0) }))
                .autocorrectionDisabled().focused($focus, equals: .pic)
            if focus == .pic {
                ChipRow(options: picSuggestions) { draft.picNameTyped($0) }
            }
        }
    }

    private var picSuggestions: [String] {
        let label = store.selfPICLabel
        var names = [label]
        if store.usualPICName != label, !store.usualPICName.isEmpty { names.append(store.usualPICName) }
        return names.filter { $0.caseInsensitiveCompare(draft.picName) != .orderedSame }
    }

    private var simulatorSection: some View {
        Section {
            TextField("Type de simulateur (ex. FNPT II)", text: $draft.simType)
                .autocorrectionDisabled().focused($focus, equals: .simType)
            if focus == .simType && !store.knownSimulators.isEmpty {
                ChipRow(options: store.knownSimulators.filter { $0 != draft.simType }) { draft.simType = $0 }
            }
            DurationField(title: "Durée", minutes: $draft.simMinutes, invalid: $invalid, key: "sim")
        } header: {
            Text("Séance de simulateur")
        } footer: {
            Text("Saisie : 1:30, 1.5 ou 2 (heures).")
        }
    }

    // MARK: - Actions

    /// Type d'aéronef déduit de l'immatriculation : table des aéronefs du serveur, puis historique des vols
    private func registrationChanged() {
        draft.registrationChanged { key in
            if let r = aircraftStore.aircrafts.first(where: { FlightDraft.normalizedReg($0.reg) == key }), !r.model.isEmpty { return r.model }
            return store.knownAircraft.first { FlightDraft.normalizedReg($0.reg) == key }?.model
        }
        refreshAutoFill()
    }

    /// Temps à remplir automatiquement : réglages du type d'aéronef (logbook) et PIC = « moi »
    private func refreshAutoFill() {
        guard draft.isNew else { return }
        let type = aircraftStore.types.first { $0.model.caseInsensitiveCompare(draft.model.trimmingCharacters(in: .whitespaces)) == .orderedSame }
        draft.applyAutoPICName(enabled: type?.autoFill.pic == true, selfLabel: store.selfPICLabel)
        let kinds = FlightDraft.autoFillKinds(for: type?.autoFill, picName: draft.picName, selfLabel: store.selfPICLabel)
        if kinds != draft.autoFillKinds { draft.setAutoFill(kinds) }
    }

    private func addTag(_ tag: String) {
        let current = draft.tags.trimmingCharacters(in: .whitespaces)
        draft.tags = current.isEmpty ? tag : (current.hasSuffix(",") ? current + " " + tag : current + ", " + tag)
    }

    /// Change quand il faut (re)calculer : une autre clé, ou des aéroports devenus connus
    private var autoNightID: String { "\(draft.nightInputKey ?? "-")|\(canComputeNight)|\(draft.nightManual)" }

    /// Demande la nuit au serveur. `automatic` : déclenché par la saisie ; sinon bouton « Recalculer » (remplace une saisie manuelle).
    private func computeNight(automatic: Bool = false) async {
        nightBusy = true; nightMessage = nil
        defer { nightBusy = false }
        do {
            if let minutes = try await store.nightMinutes(for: draft) {
                draft.applyCalculatedNight(minutes)
                nightIsAutomatic = true
            } else {
                nightMessage = String(localized: "Le serveur n'a pas pu calculer la nuit pour ce vol.")
            }
        } catch {
            if !automatic { nightMessage = error.localizedDescription }
        }
    }

    private func save() async {
        focus = nil                                           // chaque champ valide sa saisie en perdant le focus
        try? await Task.sleep(for: .milliseconds(120))
        guard invalid.isEmpty else { errorMessage = String(localized: "Corrigez les champs en rouge."); return }
        guard draft.validate().isEmpty else { showIssues = true; return }
        saving = true
        defer { saving = false }
        do {
            try await store.save(draft, routeKnown: airports.coordinate(depCode) != nil && airports.coordinate(arrCode) != nil)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

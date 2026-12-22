import SwiftUI

struct ProfileView: View {
    @Environment(Session.self) private var session
    @Environment(FlightStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(ExpiryNotifier.self) private var notifier
    @Environment(AircraftStore.self) private var aircraftStore
    @State private var path = NavigationPath()
    @State private var confirmLogout = false
    @AppStorage("appearance") private var appearance = AppearancePreference.system.rawValue

    var body: some View {
        NavigationStack(path: $path) {
            PageList {
                if let date = store.cachedAt {
                    Section { OfflineBanner(date: date) }
                }
                if session.compatibilityMessage != nil {
                    Section { CompatibilityBanner() }
                }

                Section("Pilote") {
                    Label(session.ownerName.isEmpty ? (session.username.isEmpty ? String(localized: "Non authentifié") : session.username)
                                                    : session.ownerName,
                          systemImage: "person.crop.circle.fill")
                    if session.authRequired && !session.username.isEmpty {
                        LabeledContent("Identifiant", value: session.username)
                    }
                }

                Section("Serveur") {
                    LabeledContent("Adresse", value: session.serverURL)
                    LabeledContent("Version", value: session.serverVersion.isEmpty ? "—" : session.serverVersion)
                    LabeledContent("Compatibilité", value: session.canWrite ? String(localized: "Validée") : String(localized: "Lecture seule"))
                    LabeledContent("Authentification", value: session.authRequired ? String(localized: "Activée") : String(localized: "Désactivée"))
                }

                Section("Logbook") {
                    NavigationLink(value: AircraftRoute.list) {
                        LabeledContent("Aéronefs", value: aircraftStore.hasLoaded ? "\(aircraftStore.aircrafts.count)" : "")
                    }
                    .desktopRowLink()
                    LabeledContent("Vols", value: "\(store.flights.count)")
                    LabeledContent("Heures de vol", value: Duration.display(store.totalMinutes))
                    LabeledContent("Dont de nuit", value: Duration.display(store.nightMinutes))
                    LabeledContent("Atterrissages", value: "\(store.landings)")
                }

                Section("Apparence") {
                    Picker("Thème", selection: $appearance) {
                        ForEach(AppearancePreference.allCases) { Text($0.label).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle("Verrouiller l'app", isOn: Binding(
                        get: { lock.isEnabled },
                        set: { on in Task { if on { await lock.enable() } else { await lock.disable() } } }))
                    if lock.isEnabled {
                        Picker("Verrouiller", selection: Binding(get: { lock.graceSeconds }, set: { lock.graceSeconds = $0 })) {
                            ForEach(AppLockPolicy.graceChoices, id: \.seconds) { Text($0.label).tag($0.seconds) }
                        }
                    }
                } header: {
                    Text("Sécurité")
                } footer: {
                    Text(lock.message ?? String(localized: "Demande \(lock.methodName) (ou le code de l'appareil) à l'ouverture. Le mot de passe du serveur est conservé dans le Keychain de l'appareil."))
                }

                Section {
                    Toggle("Rappels d'échéance", isOn: Binding(
                        get: { notifier.isEnabled },
                        set: { on in Task { if on { await notifier.enable() } else { await notifier.disable() } } }))
                    if notifier.isEnabled {
                        LabeledContent("Rappels programmés", value: "\(notifier.scheduledCount)")
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text(notifier.message ?? String(localized: "Licences : 90, 30 et 7 jours avant, puis le jour même. Currency : 14 et 3 jours avant, puis le jour même. À 9 h, sur cet appareil."))
                }

                Section {
                    Button("Se déconnecter", role: .destructive) { confirmLogout = true }
                } footer: {
                    Text("Le jeton et le mot de passe enregistrés sur cet appareil sont supprimés.")
                }
            }
            .navigationTitle("Profil")
            .themedPage()
            .aircraftDestinations()
            .task { await notifier.refreshStatus() }
            .confirmationDialog("Se déconnecter du serveur ?", isPresented: $confirmLogout, titleVisibility: .visible) {
                Button("Se déconnecter", role: .destructive) { session.logout() }
            }
        }
    }
}

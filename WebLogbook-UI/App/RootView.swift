import SwiftUI

/// Aiguillage : connexion, logbook, verrouillage
struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(FlightStore.self) private var store
    @Environment(AirportStore.self) private var airports
    @Environment(ValidityStore.self) private var validity
    @Environment(AircraftStore.self) private var aircraftStore
    @Environment(AppLock.self) private var lock
    @Environment(ExpiryNotifier.self) private var notifier
    @Environment(\.scenePhase) private var scenePhase

    /// iOS masque le logbook dès que l'app quitte le premier plan ; sur Mac, perdre le focus ne doit pas le cacher
    private var hidesWhenInactive: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    var body: some View {
        Group {
            switch session.state {
            case .starting:
                ProgressView("Chargement…")
            case .loggedOut:
                LoginView()
            case .loggedIn:
                MainTabs()
            }
        }
        .task {
            DownloadedFile.removeTemporaryFiles()            // documents ouverts lors d'un lancement précédent
            await session.restore()
        }
        // verrouillage : le logbook est masqué tant que l'app est verrouillée ou hors du premier plan (aperçu multitâche)
        .overlay { if lock.isEnabled && (lock.isLocked || (hidesWhenInactive && scenePhase != .active)) { LockView() } }
        .onChange(of: scenePhase) { _, phase in lock.scenePhaseChanged(phase) }
        .onChange(of: session.state) { _, newValue in
            guard newValue == .loggedOut else { return }
            store.reset(); airports.reset(); validity.reset(); aircraftStore.reset()
            DownloadedFile.removeTemporaryFiles()
            Task { await notifier.clearScheduled() }        // les rappels citent des licences : ils ne survivent pas à la déconnexion
        }
        .onChange(of: store.sessionExpired) { _, expired in
            if expired { session.sessionLost() }
        }
    }
}

struct MainTabs: View {
    @Environment(FlightStore.self) private var store
    @Environment(Session.self) private var session
    @Environment(ValidityStore.self) private var validity
    @Environment(ExpiryNotifier.self) private var notifier
    // onglet de départ ; en debug, `-debugTab N` le choisit (valeur fixée à la création : pas de course avec TabView)
    @State private var selection: Int = {
        #if DEBUG
        return UserDefaults.standard.integer(forKey: "debugTab")
        #else
        return 0
        #endif
    }()

    var body: some View {
        TabView(selection: $selection) {
            Tab("Mes vols", systemImage: "airplane", value: 0) {
                #if os(macOS)
                FlightsMacView().desktopTextSize()
                #else
                FlightsView()
                #endif
            }
            Tab("Carte", systemImage: "map", value: 1) { FlightMapView().desktopTextSize() }
            Tab("Statistiques", systemImage: "chart.bar.xaxis", value: 2) { StatisticsView().desktopTextSize() }
            #if os(macOS)
            // la barre latérale a la place d'un accès direct (sur iOS : Profil > Aéronefs)
            Tab("Aéronefs", systemImage: "airplane.circle", value: 5) {
                NavigationStack { AircraftsView().aircraftDestinations() }.desktopTextSize()
            }
            #endif
            Tab("Licences", systemImage: "checkmark.seal", value: 3) { ValidityView().desktopTextSize() }
            Tab("Profil", systemImage: "person", value: 4) { ProfileView().desktopTextSize() }
        }
        #if os(macOS)
        .tabViewStyle(.sidebarAdaptable)
        #endif
        // les vols alimentent tous les onglets : on les charge ici, pas dans l'un d'eux
        .task { await validity.load() }
        // rappels d'échéance : recalculés quand les vols, licences ou règles changent (pas sur des données hors ligne)
        .task(id: "\(store.revision)|\(validity.revision)|\(notifier.isEnabled)") {
            guard store.hasLoaded, validity.hasLoaded, !store.isOffline, !validity.isOffline else { return }
            let currencies = !session.currencyVerified ? [] : validity.currencyItems(flights: store.flights)
                .map { ExpiryNotificationPlanner.CurrencyExpiry(id: $0.rule.uuid, name: $0.rule.name, expiry: $0.expiry) }
            await notifier.sync(ExpiryNotificationPlanner.plan(licenses: validity.licenses, currencies: currencies, now: Date()))
        }
        .task {
            if !store.hasLoaded { await store.load() }
        }
    }
}

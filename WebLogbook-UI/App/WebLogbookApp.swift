import SwiftUI

@main
struct WebLogbookApp: App {
    @State private var session: Session
    @State private var store: FlightStore
    @State private var airports: AirportStore
    @State private var validity: ValidityStore
    @State private var lock = AppLock()
    @State private var notifier = ExpiryNotifier()
    @State private var aircraftStore: AircraftStore
    @AppStorage("appearance") private var appearance = AppearancePreference.system.rawValue

    init() {
        let session = Session()
        _session = State(initialValue: session)
        _store = State(initialValue: FlightStore(api: session.api))
        _airports = State(initialValue: AirportStore(api: session.api))
        _validity = State(initialValue: ValidityStore(api: session.api))
        _aircraftStore = State(initialValue: AircraftStore(api: session.api))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(store)
                .environment(airports)
                .environment(validity)
                .environment(lock)
                .environment(notifier)
                .environment(aircraftStore)
                .preferredColorScheme(AppearancePreference(rawValue: appearance)?.scheme)
                #if os(macOS)
                .frame(minWidth: 900, minHeight: 600)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 800)
        #endif
    }
}

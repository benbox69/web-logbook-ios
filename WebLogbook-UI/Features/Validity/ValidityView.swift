import SwiftUI

enum ValidityRoute: Hashable {
    case currency(String)
    case license(String)
}

struct ValidityView: View {
    @Environment(FlightStore.self) private var store
    @Environment(ValidityStore.self) private var validity
    @Environment(Session.self) private var session
    @State private var path: [ValidityRoute] = []
    private enum NewItem: String, Identifiable { case license, currency; var id: String { rawValue } }
    @State private var newItem: NewItem?

    var body: some View {
        NavigationStack(path: $path) {
            let items = validity.currencyItems(flights: store.flights)
            PageList {
                if let date = validity.cachedAt {
                    Section { OfflineBanner(date: date) }
                }
                if let message = validity.errorMessage, validity.hasLoaded {
                    Section { Label(message, systemImage: "wifi.exclamationmark").foregroundStyle(.orange) }
                }
                let counts = validity.licenseCounts()
                if counts.expired + counts.warning > 0 {
                    Section {
                        if counts.expired > 0 {
                            Label("\(counts.expired) licences expirées",
                                  systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                        }
                        if counts.warning > 0 {
                            Label(String(localized: "\(counts.warning) licences à renouveler") + " (" + String(localized: "moins de \(validity.warningDays) jours") + ")",
                                  systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                    .desktopSection(.banner)
                }
                if !items.isEmpty {
                    Section {
                        ForEach(items) { item in
                            NavigationLink(value: ValidityRoute.currency(item.rule.uuid)) { CurrencyRow(item: item) }.desktopRowLink()
                        }
                    } header: {
                        Text("Currency")
                    } footer: {
                        if session.currencyVerified || session.serverVersion.isEmpty {
                            Text("Calculée sur vos vols, comme dans l'interface web.")
                        } else {
                            Label("Version \(session.serverVersion) du serveur : son calcul de currency diffère de celui reproduit par l'app. Valeurs indicatives, à vérifier sur l'interface web.",
                                  systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                    .desktopSection(.tiles)
                }
                if !validity.licenses.isEmpty {
                    Section("Licences et qualifications") {
                        ForEach(validity.licenses) { license in
                            NavigationLink(value: ValidityRoute.license(license.uuid)) { LicenseRow(license: license) }.desktopRowLink()
                        }
                    }
                    .desktopSection(.tiles)
                }
            }
            .navigationTitle("Licences et currency")
            .themedPage()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { newItem = .license } label: { Label("Nouvelle licence", systemImage: "person.text.rectangle") }
                        Button { newItem = .currency } label: { Label("Nouvelle règle de currency", systemImage: "checkmark.seal") }
                    } label: { Image(systemName: "plus") }
                    .disabled(!session.canWrite || validity.isOffline)
                    .accessibilityLabel("Ajouter")
                    .accessibilityIdentifier("validity-add")
                }
            }
            .sheet(item: $newItem) { item in
                switch item {
                case .license: LicenseFormView(title: "Nouvelle licence", draft: LicenseDraft())
                case .currency: CurrencyFormView(title: "Nouvelle règle de currency", draft: CurrencyDraft())
                }
            }
            .navigationDestination(for: ValidityRoute.self) { route in
                switch route {
                case .currency(let id): CurrencyDetailView(ruleID: id)
                case .license(let id): LicenseDetailView(licenseID: id)
                }
            }
            .refreshable { await validity.load(); await store.load() }
            .overlay { overlayContent(items) }
        }
    }

    @ViewBuilder private func overlayContent(_ items: [ValidityStore.CurrencyItem]) -> some View {
        if !validity.hasLoaded {
            if validity.isLoading {
                ProgressView("Chargement…")
            } else if let message = validity.errorMessage {
                ContentUnavailableView {
                    Label("Impossible de charger les licences et le currency", systemImage: "wifi.exclamationmark")
                } description: { Text(message) } actions: {
                    Button("Réessayer") { Task { await validity.load() } }
                }
            }
        } else if items.isEmpty && validity.licenses.isEmpty {
            ContentUnavailableView("Rien à suivre", systemImage: "checkmark.seal",
                                   description: Text("Aucune règle de currency ni licence n'est définie sur le serveur."))
        }
    }
}

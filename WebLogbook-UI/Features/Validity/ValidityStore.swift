import Foundation
import Observation

/// Currency (règles de récence) et licences : lecture, et écriture sur les versions de serveur validées.
/// Les règles viennent du serveur ; leur évaluation (« suis-je à jour ? ») est calculée ici
/// à partir des vols, comme le fait l'interface web.
@Observable @MainActor
final class ValidityStore {
    private(set) var rules: [CurrencyRule] = []
    private(set) var aircrafts: [AircraftRecord] = []
    private(set) var licenses: [License] = []
    private(set) var warningDays = 90
    private(set) var isLoading = false
    private(set) var hasLoaded = false
    /// Change à chaque chargement réussi (les rappels d'échéance en dépendent)
    private(set) var revision = 0
    private(set) var errorMessage: String?
    /// Données lues dans la copie locale (réseau injoignable)
    private(set) var cachedAt: Date?
    var isOffline: Bool { cachedAt != nil }

    private let api: APIClient
    private let engine = CurrencyEngine()

    init(api: APIClient) { self.api = api }

    /// Le chargement continue même si l'écran qui l'a demandé disparaît : sinon la requête annulée s'afficherait comme une
    /// panne du serveur. Un second appel attend le chargement en cours.
    func load() async {
        if let loading { return await loading.value }
        let task = Task { await fetch() }
        loading = task
        await task.value
        loading = nil
    }
    private var loading: Task<Void, Never>?

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }
        do {
            async let r = api.currencyRules()
            async let a = api.aircraftList()
            async let l = api.licenses()
            let (ruleResult, aircrafts, licenses) = try await (r, a, l)
            self.rules = ruleResult.rules; self.aircrafts = aircrafts; self.licenses = licenses
            cachedAt = ruleResult.cachedAt
            warningDays = (try? await api.licenseWarningPeriod()) ?? 90
            errorMessage = nil
            hasLoaded = true
            revision += 1
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Écriture (refusée par `APIClient` tant que la version du serveur n'est pas validée)

    func save(license draft: LicenseDraft, file: DownloadedFile? = nil) async throws {
        let issues = draft.validate()
        guard issues.isEmpty else { throw APIError.invalid(issues[0]) }
        try await api.saveLicense(draft, file: file)
        await load()
    }

    func delete(license uuid: String) async throws { try await api.deleteLicense(uuid: uuid); await load() }

    func removeDocument(ofLicense uuid: String) async throws { try await api.deleteLicenseDocument(uuid: uuid); await load() }

    func save(currency draft: CurrencyDraft) async throws {
        let issues = draft.validate()
        guard issues.isEmpty else { throw APIError.invalid(issues[0]) }
        try await api.saveCurrency(draft)
        await load()
    }

    func delete(currency uuid: String) async throws { try await api.deleteCurrency(uuid: uuid); await load() }

    func licenseFile(_ uuid: String) async throws -> DownloadedFile { try await api.licenseFile(uuid: uuid) }

    func reset() {
        rules = []; aircrafts = []; licenses = []; hasLoaded = false; errorMessage = nil; cachedAt = nil
    }

    // MARK: - Résultats

    struct CurrencyItem: Identifiable {
        let rule: CurrencyRule
        let evaluation: CurrencyEngine.Evaluation?     // nil : logbook vide
        let expiry: Date?
        let percent: Double
        let level: CurrencyEngine.Level
        var id: String { rule.uuid }
    }

    /// Évaluation de toutes les règles sur les vols donnés
    func currencyItems(flights: [Flight], now: Date = Date()) -> [CurrencyItem] {
        rules.map { rule in
            let evaluation = engine.evaluate(flights: flights, rule: rule, aircrafts: aircrafts, now: now)
            let expiry = engine.expiry(flights: flights, rule: rule, aircrafts: aircrafts, now: now)
            let percent = CurrencyEngine.percent(current: evaluation?.current ?? 0, target: rule.targetValue)
            let level = CurrencyEngine.level(meets: evaluation?.meetsRequirement ?? false, percent: percent,
                                             comparison: rule.comparison)
            return CurrencyItem(rule: rule, evaluation: evaluation, expiry: expiry, percent: percent, level: level)
        }
    }

    /// Nombre de licences expirées / bientôt expirées (pastille de l'onglet)
    func licenseCounts(now: Date = Date()) -> (warning: Int, expired: Int) {
        var warning = 0, expired = 0
        for l in licenses {
            switch l.level(warningDays: warningDays, now: now) {
            case .expired?: expired += 1
            case .warning?: warning += 1
            default: break
            }
        }
        return (warning, expired)
    }

    /// Expiration d'une règle vue comme dans le tableau de l'interface web (nil = « — »)
    func expiryInfo(_ item: CurrencyItem, now: Date = Date()) -> Expiry? {
        guard let date = item.expiry else { return nil }
        let cal = Calendar(identifier: .gregorian)
        let text = String(format: "%02d/%02d/%04d", cal.component(.day, from: date), cal.component(.month, from: date), cal.component(.year, from: date))
        return Expiry.calculate(validUntil: text, now: now)
    }
}

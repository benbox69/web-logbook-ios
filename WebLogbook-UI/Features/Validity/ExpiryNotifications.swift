import Foundation

/// Une notification à programmer
nonisolated struct PlannedNotification: Equatable, Sendable {
    let id: String
    let title: String
    let body: String
    let fireDate: Date
}

/// Calcule les rappels d'échéance des licences et des currency. Logique pure : aucune notification n'est envoyée ici.
///
/// Une licence « valable jusqu'au D » l'est toute la journée D (voir `Expiry`). Les rappels partent à 9 h,
/// J-90, J-30, J-7 puis le jour même pour les licences ; J-14, J-3 puis le jour même pour les currency.
nonisolated enum ExpiryNotificationPlanner {
    static let licenseLeadDays = [90, 30, 7, 0]
    static let currencyLeadDays = [14, 3, 0]
    /// iOS garde au plus 64 notifications en attente : on s'arrête à 60 en gardant les plus proches
    static let maxPending = 60

    struct CurrencyExpiry: Sendable {
        let id: String
        let name: String
        let expiry: Date?
    }

    static func plan(licenses: [License], currencies: [CurrencyExpiry], now: Date,
                     calendar: Calendar = Calendar(identifier: .gregorian), hour: Int = 9) -> [PlannedNotification] {
        var planned: [PlannedNotification] = []

        func add(id: String, title: String, name: String, endDay: Date, leads: [Int], isLicense: Bool) {
            for lead in leads {
                guard let day = calendar.date(byAdding: .day, value: -lead, to: endDay),
                      let fire = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                      fire > now else { continue }
                let body: String
                switch lead {
                case 0: body = String(localized: "\(name) : dernier jour de validité aujourd'hui.")
                case 1: body = isLicense ? String(localized: "\(name) : expire demain.") : String(localized: "\(name) : plus valable après demain.")
                default:
                    let day = endDay.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year().locale(.current))
                    body = isLicense ? String(localized: "\(name) : expire dans \(lead) jours (le \(day)).")
                                     : String(localized: "\(name) : plus valable après dans \(lead) jours (le \(day)).")
                }
                planned.append(PlannedNotification(id: "\(id)-\(lead)", title: title, body: body, fireDate: fire))
            }
        }

        for l in licenses {
            guard !l.validUntil.isEmpty, let parsed = FlightDate.parse(l.validUntil) else { continue }
            add(id: "license-\(l.uuid)", title: String(localized: "Licence à renouveler"), name: l.name.isEmpty ? l.category : l.name,
                endDay: calendar.startOfDay(for: parsed), leads: licenseLeadDays, isLicense: true)
        }
        for c in currencies {
            guard let expiry = c.expiry else { continue }
            add(id: "currency-\(c.id)", title: String(localized: "Currency"), name: c.name,
                endDay: calendar.startOfDay(for: expiry), leads: currencyLeadDays, isLicense: false)
        }

        return Array(planned.sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }.prefix(maxPending))
    }
}

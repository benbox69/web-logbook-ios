import SwiftUI

/// Libellés des métriques et périodes d'une règle de currency
enum CurrencyLabels {
    static func metric(_ m: String) -> String {
        switch m {
        case "time.total_time": String(localized: "Temps total")
        case "time.se_time": String(localized: "Monomoteur")
        case "time.me_time": String(localized: "Multimoteur")
        case "time.mcc_time": String(localized: "MCC")
        case "time.night_time": String(localized: "Nuit")
        case "time.ifr_time": String(localized: "IFR")
        case "time.pic_time": String(localized: "Commandant de bord")
        case "time.co_pilot_time": String(localized: "Co-pilote")
        case "time.dual_time": String(localized: "Double commande")
        case "time.instructor_time": String(localized: "Instructeur")
        case "time.cc_time": String(localized: "Navigation")
        case "landings.all": String(localized: "Atterrissages")
        case "landings.day": String(localized: "Atterrissages de jour")
        case "landings.night": String(localized: "Atterrissages de nuit")
        case "sim.time": String(localized: "Simulateur")
        default: m
        }
    }

    static func timeFrame(_ tf: CurrencyRule.TimeFrame) -> String {
        switch tf.unit {
        case "calendar_months": String(localized: "\(tf.value) mois calendaires")
        case "calendar_years": String(localized: "\(tf.value) années calendaires")
        case "since": tf.since.isEmpty ? "—" : String(localized: "depuis le \(FlightDate.display(tf.since))")
        case "all_time": String(localized: "depuis toujours")
        default: String(localized: "\(tf.value) jours")
        }
    }

    /// Heures décimales → "2 h 30" ; atterrissages → entier
    static func value(_ v: Double, metric: String) -> String {
        if metric.contains("landings") { return String(Int(v.rounded())) }
        if metric.contains("time") { return Duration.display(Int((v * 60 + 1e-6).rounded(.down))) }
        return String(format: "%g", v)
    }

    static func date(_ d: Date) -> String { FlightDate.display(d) }
}

extension CurrencyEngine.Level {
    var color: Color {
        switch self { case .success: Theme.success; case .warning: Theme.warning; case .error: Theme.danger }
    }
    var icon: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "xmark.octagon.fill"
        }
    }
}

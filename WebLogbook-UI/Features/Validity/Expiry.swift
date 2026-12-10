import Foundation

/// Temps restant avant une échéance (licence ou currency), calculé comme l'interface web
/// (`calculateExpiry` de `Licensing/helpers.jsx`, dayjs) : même nombre de mois et de jours.
nonisolated struct Expiry: Hashable, Sendable {
    let months: Int
    let days: Int
    /// Jours entiers restants, arrondis vers zéro : une échéance « aujourd'hui » vaut 0 (encore valable),
    /// elle n'est expirée qu'à partir de demain.
    let diffDays: Int

    var isExpired: Bool { diffDays < 0 }

    /// "2 mois 5 jours", "0 jour" ; "Expiré" si dépassée
    var text: String {
        if isExpired { return String(localized: "Expiré") }
        let d = String(localized: "\(days) jours")
        return months > 0 ? String(localized: "\(months) mois") + " " + d : d
    }

    /// Même calcul que `calculateExpiry(validUntil)`. nil si la date est illisible.
    static func calculate(validUntil: String, now: Date = Date(),
                          calendar: Calendar = Calendar(identifier: .gregorian)) -> Expiry? {
        guard !validUntil.isEmpty, let parsed = FlightDate.parse(validUntil) else { return nil }
        let expiryDate = calendar.startOfDay(for: parsed)
        let d = DayJSDiff(calendar: calendar)

        let months = d.diff(expiryDate, now, .month)
        let shifted = calendar.dayjsAddMonths(now, months)
        return Expiry(months: months, days: d.diff(expiryDate, shifted, .day), diffDays: d.diff(expiryDate, now, .day))
    }
}

/// Différence entre deux dates à la manière de `dayjs().diff(...)`
nonisolated struct DayJSDiff: Sendable {
    enum Unit { case month, day }
    let calendar: Calendar

    private func ms(_ d: Date) -> Double { (d.timeIntervalSince1970 * 1000).rounded() }
    private func offsetMs(_ d: Date) -> Double { Double(calendar.timeZone.secondsFromGMT(for: d)) * 1000 }

    /// `a.diff(b, unit)` : entier arrondi vers zéro (`absFloor`)
    func diff(_ a: Date, _ b: Date, _ unit: Unit) -> Int {
        let result: Double
        switch unit {
        case .month:
            result = monthDiff(a, b)
        case .day:
            let zoneDelta = offsetMs(b) - offsetMs(a)
            result = (ms(a) - ms(b) - zoneDelta) / 86_400_000
        }
        return Self.absFloor(result)
    }

    /// `n < 0 ? Math.ceil(n) || 0 : Math.floor(n)`
    private static func absFloor(_ n: Double) -> Int {
        if n < 0 { let c = n.rounded(.up); return c == 0 ? 0 : Int(c) }
        return Int(n.rounded(.down))
    }

    private func comps(_ d: Date) -> (year: Int, month: Int, day: Int) {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return (c.year ?? 0, (c.month ?? 1) - 1, c.day ?? 1)   // mois 0-11 comme JavaScript
    }

    /// `monthDiff` de dayjs (algorithme de moment.js)
    private func monthDiff(_ a: Date, _ b: Date) -> Double {
        let ca = comps(a), cb = comps(b)
        if ca.day < cb.day { return -monthDiff(b, a) }
        let whole = (cb.year - ca.year) * 12 + (cb.month - ca.month)
        let anchor = calendar.dayjsAddMonths(a, whole)
        let c = ms(b) - ms(anchor) < 0
        let anchor2 = calendar.dayjsAddMonths(a, whole + (c ? -1 : 1))
        let denominator = c ? (ms(anchor) - ms(anchor2)) : (ms(anchor2) - ms(anchor))
        let value = -(Double(whole) + (ms(b) - ms(anchor)) / denominator)
        return value.isNaN ? 0 : value + 0   // `+(-x || 0)` ; -0 → 0
    }
}

extension Calendar {
    /// `dayjs().add(n, 'month')` : le jour du mois est ramené au dernier jour du mois d'arrivée s'il n'existe pas
    /// (31 mars − 1 mois = 28 février) et l'heure est conservée.
    ///
    /// À utiliser À LA PLACE de `date(byAdding: .month, …)` : celui de Foundation déborde parfois vers le mois suivant
    /// quand on recule (30/10/2028 − 32 mois = 01/03/2026 au lieu de 28/02/2026).
    nonisolated func dayjsAddMonths(_ date: Date, _ n: Int) -> Date {
        let c = dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        guard let year = c.year, let month = c.month, let day = c.day else { return date }
        let index = year * 12 + (month - 1) + n
        let y = Int((Double(index) / 12).rounded(.down))
        let m = index - y * 12 + 1
        guard let first = self.date(from: DateComponents(year: y, month: m, day: 1)),
              let days = range(of: .day, in: .month, for: first)?.count else { return date }
        let comps = DateComponents(year: y, month: m, day: min(day, days),
                                   hour: c.hour, minute: c.minute, second: c.second, nanosecond: c.nanosecond)
        return self.date(from: comps) ?? date
    }
}


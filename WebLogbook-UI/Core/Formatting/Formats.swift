import Foundation

/// Durées : le serveur renvoie "H:MM", "HH:MM" ou des heures décimales ("1.5")
/// selon le réglage « time_fields_auto_format » (ARCHITECTURE_SETTINGS).
nonisolated enum Duration {
    /// Convertit une durée texte en minutes (0 si vide ou illisible).
    static func minutes(from text: String) -> Int {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return 0 }

        if t.contains(":") {
            let parts = t.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2,
                  let h = Int(parts[0]), let m = Int(parts[1]) else { return 0 }
            return h * 60 + m
        }
        if let hours = Double(t.replacingOccurrences(of: ",", with: ".")) {
            return Int((hours * 60).rounded())
        }
        return 0
    }

    /// Saisie utilisateur d'une durée : "1:05", "01:05", "1.5" ou "1,5" (heures décimales), "2" (heures).
    /// "" → 0. nil = illisible. Au plus 99 h.
    static func parseInput(_ input: String) -> Int? {
        let t = input.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return 0 }
        if t.contains(":") {
            let p = t.split(separator: ":", omittingEmptySubsequences: false)
            guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]), h >= 0, h <= 99, m >= 0, m < 60 else { return nil }
            return h * 60 + m
        }
        let dec = t.replacingOccurrences(of: ",", with: ".")
        guard dec.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), dec.filter({ $0 == "." }).count <= 1,
              let hours = Double(dec), hours >= 0, hours < 100 else { return nil }
        return Int((hours * 60).rounded())
    }

    /// "238 h 45"
    static func display(_ minutes: Int) -> String {
        let h = minutes / 60
        let m = minutes % 60
        return "\(h) h \(String(format: "%02d", m))"
    }

    /// "HH:MM", format attendu par le serveur 4.x à l'écriture
    static func hhmm(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "H:MM" (durée d'un champ personnalisé lue en minutes sur un serveur 5.x)
    static func short(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}

/// Dates : 4.x renvoie "DD/MM/YYYY" (et `m_date` = "YYYYMMDD"),
/// 5.x renvoie "YYYY-MM-DD".
nonisolated enum FlightDate {
    static func parse(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        var c = DateComponents()
        c.hour = 12 // midi : pas de décalage de jour selon le fuseau

        if t.count == 8, let _ = Int(t) { // YYYYMMDD
            c.year = Int(t.prefix(4)); c.month = Int(t.dropFirst(4).prefix(2)); c.day = Int(t.suffix(2))
        } else if t.contains("/") { // DD/MM/YYYY
            let p = t.split(separator: "/")
            guard p.count == 3 else { return nil }
            c.day = Int(p[0]); c.month = Int(p[1]); c.year = Int(p[2])
        } else if t.contains("-") { // YYYY-MM-DD
            let p = t.split(separator: "-")
            guard p.count == 3 else { return nil }
            c.year = Int(p[0]); c.month = Int(p[1]); c.day = Int(p[2])
        } else {
            return nil
        }
        return Calendar(identifier: .gregorian).date(from: c)
    }

    /// Date au format du serveur : "DD/MM/YYYY" (4.x) ou "YYYY-MM-DD" (5.x)
    static func serverString(_ date: Date, format: ServerAPIFormat = .v4) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        switch format {
        case .v4: return String(format: "%02d/%02d/%04d", c.day ?? 1, c.month ?? 1, c.year ?? 1970)
        case .v5: return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
        }
    }

    /// Date renvoyée par le serveur, affichée selon la région de l'appareil (texte d'origine si illisible)
    static func display(_ text: String, locale: Locale = .current) -> String {
        parse(text).map { display($0, locale: locale) } ?? text
    }

    /// Date courte selon la région : "31/12/2030" en France, "12/31/2030" aux États-Unis
    static func display(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: locale))
    }
}

/// Formats de l'API selon la version du serveur.
/// - 4.x : durées en texte "HH:MM", dates "JJ/MM/AAAA", heures de départ/arrivée "HH:MM" ;
/// - 5.x : durées en minutes (entiers), dates "AAAA-MM-JJ", heures "HHMM" (comme l'interface web).
/// La LECTURE accepte les deux formats ; ce choix ne sert qu'à l'ÉCRITURE.
nonisolated enum ServerAPIFormat: Sendable, Equatable {
    case v4, v5

    /// D'après la version annoncée par le serveur ("5.0.0-beta2" → v5) ; v4 si illisible
    static func forVersion(_ version: String?) -> ServerAPIFormat {
        let v = (version ?? "").trimmingCharacters(in: .whitespaces)
        guard let major = Int(v.prefix { $0.isNumber }) else { return .v4 }
        return major >= 5 ? .v5 : .v4
    }
}

/// Valeur JSON écrite tantôt en texte (4.x), tantôt en nombre (5.x)
nonisolated enum WireValue: Encodable, Sendable, Equatable {
    case text(String)
    case int(Int)

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .text(let s): try c.encode(s)
        case .int(let i): try c.encode(i)
        }
    }

    /// Durée en minutes au format du serveur ; `blankIfZero` : "" en 4.x pour une durée nulle (0 en 5.x)
    static func duration(_ minutes: Int, format: ServerAPIFormat, blankIfZero: Bool = true) -> WireValue {
        switch format {
        case .v5: return .int(max(0, minutes))
        case .v4: return .text(blankIfZero && minutes <= 0 ? "" : Duration.hhmm(minutes))
        }
    }
}

extension Date {
    /// "28 oct. 2026"
    var shortText: String {
        formatted(.dateTime.day().month(.abbreviated).year().locale(.current))
    }
    /// "octobre 2026"
    var monthText: String {
        formatted(.dateTime.month(.wide).year().locale(.current))
    }
}

extension String {
    /// Première lettre en majuscule, le reste inchangé ("mercredi 28 octobre" → "Mercredi 28 octobre")
    var firstUppercased: String { prefix(1).uppercased() + dropFirst() }
}

/// Heure du jour saisie à la main : "19:00", "9:05", "1900", "905"
nonisolated enum TimeOfDay {
    /// "HH:MM" normalisé ; "" si vide ; nil si illisible
    static func normalize(_ input: String) -> String? {
        let t = input.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return "" }
        let h: Int, m: Int
        if t.contains(":") {
            let p = t.split(separator: ":", omittingEmptySubsequences: false)
            guard p.count == 2, let a = Int(p[0]), let b = Int(p[1]) else { return nil }
            h = a; m = b
        } else if t.allSatisfy({ $0.isASCII && $0.isNumber }), t.count == 3 || t.count == 4 {
            h = Int(t.dropLast(2)) ?? -1; m = Int(t.suffix(2)) ?? -1
        } else {
            return nil
        }
        guard (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return String(format: "%02d:%02d", h, m)
    }

    /// Heure du serveur ("0930" en 5.x, "09:30" en 4.x) affichée "09:30" ; texte d'origine si illisible
    static func display(_ text: String) -> String { normalize(text) ?? text }

    static func minutes(_ hhmm: String) -> Int? {
        guard let n = normalize(hhmm), !n.isEmpty else { return nil }
        let p = n.split(separator: ":")
        return Int(p[0])! * 60 + Int(p[1])!
    }

    /// Durée entre deux heures, en passant minuit si besoin ; nil si une heure manque ou si elles sont égales
    static func elapsed(from dep: String, to arr: String) -> Int? {
        guard let a = minutes(dep), let b = minutes(arr) else { return nil }
        let diff = ((b - a) % 1440 + 1440) % 1440
        return diff == 0 ? nil : diff
    }
}

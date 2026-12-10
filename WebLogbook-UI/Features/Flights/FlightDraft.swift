import Foundation

/// Corps JSON attendu par le serveur (4.x ou 5.x, voir `ServerAPIFormat`) pour créer, modifier ou calculer la nuit d'un vol.
/// Les noms de champs sont ceux de `models.FlightRecord` côté serveur.
nonisolated struct FlightPayload: Encodable, Sendable {
    struct Leg: Encodable, Sendable { var place: String; var time: String }
    struct Aircraft: Encodable, Sendable {
        var model: String; var regName: String
        enum CodingKeys: String, CodingKey { case model; case regName = "reg_name" }
    }
    struct Times: Encodable, Sendable {
        var se, me, mcc, total, night, ifr, pic, coPilot, dual, instructor: WireValue
        enum CodingKeys: String, CodingKey {
            case se = "se_time", me = "me_time", mcc = "mcc_time", total = "total_time", night = "night_time"
            case ifr = "ifr_time", pic = "pic_time", coPilot = "co_pilot_time", dual = "dual_time"
            case instructor = "instructor_time"
        }
    }
    struct Landings: Encodable, Sendable { var day: Int; var night: Int }
    struct Simulator: Encodable, Sendable { var type: String; var time: WireValue }

    var uuid: String?
    var date: String
    var departure: Leg
    var arrival: Leg
    var aircraft: Aircraft
    var time: Times
    var landings: Landings
    var sim: Simulator
    var picName: String
    var remarks: String
    var customFields: String
    var tags: String
    var distance: Double

    enum CodingKeys: String, CodingKey {
        case uuid, date, departure, arrival, aircraft, time, landings, sim, remarks, tags, distance
        case picName = "pic_name", customFields = "custom_fields"
    }

    /// `/logbook/night` veut les heures SANS « : » ("1900")
    func forNightCalculation() -> FlightPayload {
        var p = self
        p.departure.time = departure.time.replacingOccurrences(of: ":", with: "")
        p.arrival.time = arrival.time.replacingOccurrences(of: ":", with: "")
        return p
    }
}

/// Un vol en cours de saisie (création, modification, duplication, vol retour).
/// Logique pure, sans interface : validation, durées, conversion vers le format du serveur.
nonisolated struct FlightDraft: Equatable, Sendable {

    enum Kind: String, CaseIterable, Identifiable, Sendable {
        case aircraft = "Vol", simulator = "Simulateur"
        var id: String { rawValue }
        var label: String { self == .aircraft ? String(localized: "Vol") : String(localized: "Simulateur") }
    }

    var uuid: String?                       // nil = création
    var kind: Kind = .aircraft
    var date: Date
    var departurePlace = "", departureTime = ""     // heure : "HH:MM" ou ""
    var arrivalPlace = "", arrivalTime = ""
    var model = "", reg = ""
    var total = 0, se = 0, me = 0, mcc = 0, night = 0, ifr = 0
    var pic = 0, coPilot = 0, dual = 0, instructor = 0       // minutes
    var dayLandings = 0, nightLandings = 0
    var simType = "", simMinutes = 0
    var picName = ""
    var remarks = "", tags = ""

    // Conservés tels quels à la modification (le serveur les écrase sinon : distance, champs personnalisés)
    var distance = 0.0
    var customFields = ""
    private(set) var originalRoute: String?

    // Comportements « automatiques » : tant qu'on n'a pas saisi la valeur à la main, elle suit le reste
    var autoTotal = true                    // total = arrivée − départ
    /// Temps à remplir avec la durée totale (réglage du type d'aéronef + commandant de bord = « moi »), création seulement
    private(set) var autoFillKinds: Set<TimeKind> = []
    private var autoFilled: Set<TimeKind> = []     // temps actuellement remplis par l'automatisme
    private var edited: Set<TimeKind> = []         // temps saisis à la main : jamais touchés
    /// Le type a été saisi à la main : il ne suit plus l'immatriculation
    var modelManual = false
    private var modelAuto = false
    private var picNameAuto = false              // le nom du PIC a été mis automatiquement (type avec « commandant » coché)
    private var picNameManual = false
    /// La nuit a été saisie à la main : le calcul automatique du serveur ne doit plus la remplacer
    var nightManual = false

    // MARK: - Création

    /// Nouveau vol : vide, hormis la date du jour (aucun champ prérempli)
    static func new(today: Date = Date()) -> FlightDraft { FlightDraft(date: today) }

    // MARK: - Depuis un vol existant

    /// Modification : tous les champs du vol sont repris
    init(editing f: Flight) {
        func hhmm(_ s: String) -> String { TimeOfDay.normalize(s) ?? "" }
        uuid = f.uuid
        kind = f.isSimulator ? .simulator : .aircraft
        date = f.dateValue ?? Date()
        departurePlace = f.departure.place; departureTime = hhmm(f.departure.time)
        arrivalPlace = f.arrival.place; arrivalTime = hhmm(f.arrival.time)
        model = f.aircraft.model; reg = f.aircraft.reg
        total = Duration.minutes(from: f.time.total)
        se = Duration.minutes(from: f.time.se); me = Duration.minutes(from: f.time.me)
        mcc = Duration.minutes(from: f.time.mcc); night = Duration.minutes(from: f.time.night)
        ifr = Duration.minutes(from: f.time.ifr); pic = Duration.minutes(from: f.time.pic)
        coPilot = Duration.minutes(from: f.time.coPilot); dual = Duration.minutes(from: f.time.dual)
        instructor = Duration.minutes(from: f.time.instructor)
        dayLandings = f.landings.day; nightLandings = f.landings.night
        simType = f.sim.type; simMinutes = Duration.minutes(from: f.sim.time)
        picName = f.picName; remarks = f.remarks; tags = f.tags
        distance = f.distance; customFields = f.customFields
        originalRoute = Self.route(departurePlace, arrivalPlace)

        let computed = TimeOfDay.elapsed(from: departureTime, to: arrivalTime)
        autoTotal = (computed == total)
    }

    private init(date: Date) { self.date = date }

    /// Copie d'un vol : un NOUVEAU vol à la date du jour, tout le reste identique
    static func duplicate(of f: Flight, today: Date = Date()) -> FlightDraft {
        var d = FlightDraft(editing: f)
        d.uuid = nil; d.date = today
        d.distance = 0; d.customFields = ""; d.originalRoute = nil
        return d
    }

    /// Vol retour : trajet inversé, heures à ressaisir, durée conservée
    static func returnFlight(of f: Flight, today: Date = Date()) -> FlightDraft {
        var d = duplicate(of: f, today: today)
        swap(&d.departurePlace, &d.arrivalPlace)
        d.departureTime = ""; d.arrivalTime = ""
        d.night = 0; d.nightLandings = 0; d.dayLandings = 0
        d.remarks = ""
        d.autoTotal = false          // la durée est reprise de l'aller
        return d
    }

    // MARK: - Calculs

    private static func route(_ a: String, _ b: String) -> String {
        a.trimmingCharacters(in: .whitespaces).uppercased() + ">" + b.trimmingCharacters(in: .whitespaces).uppercased()
    }

    var isNew: Bool { uuid == nil }
    var route: String { Self.route(departurePlace, arrivalPlace) }
    /// Modification d'un vol dont le trajet a changé : la distance doit être redemandée au serveur
    var routeChanged: Bool { originalRoute != nil && originalRoute != route }

    /// Durée déduite des heures de départ et d'arrivée
    var elapsedFromTimes: Int? { TimeOfDay.elapsed(from: departureTime, to: arrivalTime) }

    /// Fixe la durée totale ; les temps à remplissage automatique la suivent
    mutating func setTotal(_ minutes: Int) {
        total = minutes
        refreshAutoFill()
    }

    // MARK: - Remplissage automatique (comme l'interface web)

    enum TimeKind: String, CaseIterable, Sendable { case se, me, mcc, ifr, pic, coPilot, dual, instructor }

    private func value(_ k: TimeKind) -> Int {
        switch k { case .se: se; case .me: me; case .mcc: mcc; case .ifr: ifr
                   case .pic: pic; case .coPilot: coPilot; case .dual: dual; case .instructor: instructor }
    }
    private mutating func set(_ k: TimeKind, _ v: Int) {
        switch k { case .se: se = v; case .me: me = v; case .mcc: mcc = v; case .ifr: ifr = v
                   case .pic: pic = v; case .coPilot: coPilot = v; case .dual: dual = v; case .instructor: instructor = v }
    }

    /// Temps à remplir : ceux cochés pour le type d'aéronef, plus le commandant de bord quand le PIC est « moi »
    static func autoFillKinds(for fill: AircraftType.AutoFill?, picName: String, selfLabel: String) -> Set<TimeKind> {
        var k = Set<TimeKind>()
        if let f = fill {
            if f.se { k.insert(.se) }; if f.me { k.insert(.me) }; if f.mcc { k.insert(.mcc) }; if f.ifr { k.insert(.ifr) }
            if f.pic { k.insert(.pic) }; if f.coPilot { k.insert(.coPilot) }; if f.dual { k.insert(.dual) }
            if f.instructor { k.insert(.instructor) }
        }
        let name = picName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty, name.caseInsensitiveCompare(selfLabel) == .orderedSame { k.insert(.pic) }
        return k
    }

    /// Change la liste des temps automatiques (type, immatriculation ou PIC modifiés)
    mutating func setAutoFill(_ kinds: Set<TimeKind>) {
        autoFillKinds = kinds
        refreshAutoFill()
    }

    /// Un temps vient d'être saisi à la main : l'automatisme ne le touche plus
    mutating func markEdited(_ k: TimeKind) { edited.insert(k); autoFilled.remove(k) }

    /// Création uniquement. Un temps vide et coché prend la durée totale ; il la suit tant qu'on ne l'a pas modifié.
    /// Un temps qui n'est plus coché (autre type d'aéronef) et qu'on avait rempli est vidé.
    private mutating func refreshAutoFill() {
        guard isNew else { return }
        for k in TimeKind.allCases {
            if autoFillKinds.contains(k), !edited.contains(k) {
                if value(k) == 0 || autoFilled.contains(k) { set(k, total); if total > 0 { autoFilled.insert(k) } else { autoFilled.remove(k) } }
            } else if autoFilled.contains(k) {
                set(k, 0); autoFilled.remove(k)
            }
        }
    }

    // MARK: - Type d'après l'immatriculation

    /// Immatriculation sans tirets ni espaces, en majuscules (F-GABC = FGABC)
    static func normalizedReg(_ s: String) -> String { s.uppercased().filter { $0.isLetter || $0.isNumber } }

    /// À appeler quand l'immatriculation change : reprend le type connu pour cet aéronef, sauf s'il a été saisi à la main.
    /// Une immatriculation qui n'est plus connue efface le type qu'on avait déduit.
    mutating func registrationChanged(lookup: (String) -> String?) {
        if model.isEmpty { modelManual = false }
        if modelManual { return }
        if let m = lookup(Self.normalizedReg(reg)), !m.isEmpty { model = m; modelAuto = true }
        else if modelAuto { model = ""; modelAuto = false }
    }

    /// Nom du PIC saisi à la main
    mutating func picNameTyped(_ text: String) {
        picName = text; picNameManual = !text.isEmpty; picNameAuto = false
    }

    /// Type d'aéronef avec « commandant de bord » coché : le nom du PIC devient « moi » (création seulement, sauf saisie manuelle).
    /// Quand le type ne le demande plus, un nom mis automatiquement est retiré.
    mutating func applyAutoPICName(enabled: Bool, selfLabel: String) {
        guard isNew else { return }
        if picName.isEmpty { picNameManual = false }
        if enabled, !picNameManual, picName.isEmpty || picNameAuto { picName = selfLabel; picNameAuto = true }
        else if !enabled, picNameAuto { picName = ""; picNameAuto = false }
    }

    /// Type saisi à la main
    mutating func modelTyped(_ text: String) {
        model = text; modelManual = !text.isEmpty; modelAuto = false
    }

    /// À appeler après un changement d'heure : recalcule la durée si elle est automatique
    mutating func timesChanged() {
        if autoTotal, let m = elapsedFromTimes { setTotal(m) }
    }

    // MARK: - Nuit calculée par le serveur

    /// Ce dont dépend la nuit : date, aéroports et heures. nil tant qu'il en manque (ou pour une séance de simulateur).
    /// Quand cette clé change, la nuit doit être recalculée.
    var nightInputKey: String? {
        guard kind == .aircraft, !departureTime.isEmpty, !arrivalTime.isEmpty else { return nil }
        let dep = departurePlace.trimmingCharacters(in: .whitespaces).uppercased()
        let arr = arrivalPlace.trimmingCharacters(in: .whitespaces).uppercased()
        guard !dep.isEmpty, !arr.isEmpty else { return nil }
        return "\(FlightDate.serverString(date))|\(dep)|\(arr)|\(departureTime)|\(arrivalTime)"
    }

    /// Applique la nuit calculée par le serveur (jamais plus que la durée du vol) ; ne tient pas compte d'une saisie manuelle
    /// (c'est à l'appelant de la respecter) et rend au calcul automatique la main sur ce champ.
    mutating func applyCalculatedNight(_ minutes: Int) {
        night = max(0, total > 0 ? min(minutes, total) : minutes)
        nightManual = false
    }

    // MARK: - Validation

    /// Problèmes bloquants, en français ; vide = le vol peut être enregistré
    func validate(now: Date = Date()) -> [String] {
        var issues: [String] = []
        let cal = Calendar(identifier: .gregorian)
        if date > (cal.date(byAdding: .day, value: 1, to: now) ?? now) { issues.append(String(localized: "La date est dans le futur.")) }

        switch kind {
        case .simulator:
            if simType.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez le type de simulateur.")) }
            if simMinutes <= 0 { issues.append(String(localized: "La durée de la séance doit être supérieure à 0.")) }
            if simMinutes > 24 * 60 { issues.append(String(localized: "La durée de la séance dépasse 24 h.")) }
        case .aircraft:
            if departurePlace.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez l'aéroport de départ.")) }
            if arrivalPlace.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez l'aéroport d'arrivée.")) }
            if reg.trimmingCharacters(in: .whitespaces).isEmpty { issues.append(String(localized: "Indiquez l'immatriculation.")) }
            if total <= 0 { issues.append(String(localized: "La durée du vol doit être supérieure à 0.")) }
            if total > 24 * 60 { issues.append(String(localized: "La durée du vol dépasse 24 h.")) }
            for (label, value) in [(String(localized: "monomoteur"), se), (String(localized: "multimoteur"), me), ("MCC", mcc), (String(localized: "nuit"), night), ("IFR", ifr),
                                   (String(localized: "commandant de bord"), pic), (String(localized: "co-pilote"), coPilot), (String(localized: "double commande"), dual),
                                   (String(localized: "instructeur"), instructor)] where value > total {
                issues.append(String(localized: "Le temps « \(label) » dépasse la durée totale."))
            }
            if dayLandings < 0 || nightLandings < 0 { issues.append(String(localized: "Nombre d'atterrissages invalide.")) }
        }
        return issues
    }

    var isValid: Bool { validate().isEmpty }

    // MARK: - Format du serveur

    /// - Parameter distance: distance à écrire ; la création l'ignore (le serveur la calcule)
    /// - Parameter format: 4.x = durées "HH:MM", dates "JJ/MM/AAAA", heures "HH:MM" ;
    ///   5.x = durées en minutes, dates "AAAA-MM-JJ", heures "HHMM" (comme l'interface web 5.x)
    func payload(distance override: Double? = nil, format: ServerAPIFormat = .v4) -> FlightPayload {
        let sim = kind == .simulator
        func t(_ minutes: Int) -> WireValue { .duration(sim ? 0 : minutes, format: format) }
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespaces) }
        func clock(_ hhmm: String) -> String { format == .v5 ? hhmm.replacingOccurrences(of: ":", with: "") : hhmm }
        return FlightPayload(
            uuid: uuid,
            date: FlightDate.serverString(date, format: format),
            departure: .init(place: sim ? "" : clean(departurePlace).uppercased(), time: sim ? "" : clock(departureTime)),
            arrival: .init(place: sim ? "" : clean(arrivalPlace).uppercased(), time: sim ? "" : clock(arrivalTime)),
            aircraft: .init(model: sim ? "" : clean(model), regName: sim ? "" : clean(reg).uppercased()),
            time: .init(se: t(se), me: t(me), mcc: t(mcc), total: sim ? t(0) : .duration(total, format: format, blankIfZero: false),
                        night: t(night), ifr: t(ifr), pic: t(pic), coPilot: t(coPilot), dual: t(dual),
                        instructor: t(instructor)),
            landings: .init(day: sim ? 0 : dayLandings, night: sim ? 0 : nightLandings),
            sim: .init(type: sim ? clean(simType) : "",
                       time: sim ? .duration(simMinutes, format: format, blankIfZero: false) : t(0)),
            picName: sim ? "" : clean(picName),
            remarks: clean(remarks),
            customFields: customFields,
            tags: clean(tags),
            distance: override ?? distance)
    }
}

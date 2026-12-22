import SwiftUI
import MapKit

struct FlightMapView: View {
    @Environment(FlightStore.self) private var store
    @Environment(AirportStore.self) private var airports

    @State private var period: StatsPeriod = .all
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?
    @State private var viewport = MapFraming.Viewport()

    private struct Route: Identifiable {
        let a: String, b: String
        var count: Int
        var id: String { a + "–" + b }
    }

    /// Vols de la période, hors simulateur
    private var flights: [Flight] {
        let now = Date()
        return store.flights.filter { !$0.isSimulator && period.contains($0.dateValue, now: now) }
    }

    /// Une ligne par paire d'aéroports (sans tenir compte du sens)
    private var routes: [Route] {
        var map: [String: Route] = [:]
        for f in flights where !f.departure.place.isEmpty && !f.arrival.place.isEmpty
                              && f.departure.place != f.arrival.place {
            let (a, b) = f.departure.place < f.arrival.place ? (f.departure.place, f.arrival.place)
                                                              : (f.arrival.place, f.departure.place)
            let key = a + "–" + b
            map[key, default: Route(a: a, b: b, count: 0)].count += 1
        }
        return map.values.sorted { $0.id < $1.id }
    }

    /// Nombre de passages par aéroport (départs + arrivées)
    private var visits: [String: Int] {
        var result: [String: Int] = [:]
        for f in flights {
            for code in [f.departure.place, f.arrival.place] where !code.isEmpty { result[code, default: 0] += 1 }
        }
        return result
    }

    /// Aéroports de la période dont la position est connue, avec leur nombre de passages
    private var located: [(point: MKMapPoint, visits: Int)] {
        visits.compactMap { code, count in airports.coordinate(code).map { (MKMapPoint($0), count) } }
    }

    private func frameAirports() {
        position = MapFraming.rect(for: located, in: viewport).map { .rect($0) } ?? .automatic
    }

    /// Recadre sans reprendre la main sur une carte déplacée par l'utilisateur ou centrée sur un aéroport
    private func refreshFrame() {
        if selected == nil, !position.positionedByUser { frameAirports() }
    }

    private var allCodes: Set<String> { Set(visits.keys) }

    var body: some View {
        NavigationStack {
            #if os(macOS)
            HStack(spacing: 0) {
                map
                Divider()
                macPanel.frame(width: 300)
            }
            .navigationTitle("Carte")
            .task(id: allCodes) { await airports.resolve(allCodes) }
            .onChange(of: period) { selected = nil; frameAirports() }
            #else
            map
                .navigationTitle("Carte")
                .navigationBarTitleDisplayMode(.inline)
                .safeAreaInset(edge: .top) {
                    periodPicker
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .background(.bar)
                }
                .safeAreaInset(edge: .bottom) { infoCard.padding(.horizontal).padding(.bottom, 8) }
                .task(id: allCodes) { await airports.resolve(allCodes) }
                .onChange(of: period) { selected = nil; frameAirports() }
            #endif
        }
    }

    private var periodPicker: some View {
        Picker("Période", selection: $period) {
            ForEach(StatsPeriod.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var map: some View {
        Map(position: $position, selection: $selected) {
            ForEach(routes) { route in
                if let from = airports.coordinate(route.a), let to = airports.coordinate(route.b) {
                    MapPolyline(coordinates: [from, to], contourStyle: .geodesic)
                        .stroke(.blue.opacity(0.55), lineWidth: min(5, 1.5 + Double(route.count) * 0.4))
                }
            }
            ForEach(visits.keys.sorted(), id: \.self) { code in
                if let coordinate = airports.coordinate(code) {
                    Marker(code, systemImage: "airplane", coordinate: coordinate)
                        .tint(.blue)
                        .tag(code)
                }
            }
        }
        .mapStyle(.standard(elevation: .flat))
        .mapControls { MapCompass(); MapScaleView() }
        .onGeometryChange(for: MapFraming.Viewport.self) {
            MapFraming.Viewport(size: $0.size, insets: $0.safeAreaInsets)
        } action: { viewport = $0; refreshFrame() }
        // les positions arrivent au fil du chargement
        .onChange(of: located.count) { refreshFrame() }
    }

    #if os(macOS)
    // MARK: - Mac : période, résumé et aéroports dans un volet à droite de la carte

    private var macPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            periodPicker.labelsHidden()
            infoCard
            Text("Aéroports").font(.headline)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(visits.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }, id: \.key) { code, count in
                        airportRow(code, count)
                    }
                }
            }
        }
        .padding(14)
        .background(Theme.background)
    }

    private func airportRow(_ code: String, _ count: Int) -> some View {
        Button {
            selected = code
            if let center = airports.coordinate(code) {
                withAnimation { position = .region(MKCoordinateRegion(center: center, latitudinalMeters: 60_000, longitudinalMeters: 60_000)) }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(code).fontWeight(.semibold)
                    if let name = airports.airports[code]?.name { Text(name).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                Text("\(count)").monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(selected == code ? AnyShapeStyle(.tint.opacity(0.18)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
    #endif

    // MARK: - Bandeau d'information

    @ViewBuilder private var infoCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let code = selected, let airport = airports.airports[code] {
                Text("\(airport.icao.isEmpty ? code : airport.icao)  ·  \(airport.name)").font(.headline)
                Text("\(airport.city), \(airport.country) — \(airport.elevation) ft — \(visits[code] ?? 0) passage(s)")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                let drawn = allCodes.filter { airports.coordinate($0) != nil }.count
                Text([String(localized: "\(drawn) aéroports"), String(localized: "\(routes.count) liaisons"), String(localized: "\(flights.count) vols")].joined(separator: " · "))
                    .font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var subtitle: String {
        let missing = allCodes.filter { airports.coordinate($0) == nil && airports.unknown.contains($0) }
        var parts = [String(localized: "\(Int(flights.reduce(0) { $0 + $1.distance }.rounded())) NM parcourus")]
        if airports.isResolving { parts.append(String(localized: "chargement des aéroports…")) }
        if !missing.isEmpty { parts.append(String(localized: "sans position : \(missing.sorted().joined(separator: ", "))")) }
        return parts.joined(separator: " · ")
    }
}

/// Cadrage de la carte : les aéroports, avec des marges qui laissent voir les repères et leur code en entier.
/// MapKit ne dézoome pas au-delà d'environ un demi-tour du monde (mesuré) sur le grand côté de la vue : si tout ne tient pas,
/// on cadre la zone qui réunit le plus de passages.
nonisolated enum MapFraming {
    struct Viewport: Equatable, Sendable {
        var size = CGSize.zero
        var insets = EdgeInsets()
    }

    typealias Airport = (point: MKMapPoint, visits: Int)

    /// Place d'un repère autour de sa pointe, en points écran : l'icône est au-dessus, le code en dessous
    private struct Margins { let side, top, bottom: Double }
    private static let comfortable = Margins(side: 28, top: 50, bottom: 30)
    /// Au plus juste (icône de 32 × 37 pt), quand le zoom minimal est atteint
    private static let tight = Margins(side: 17, top: 41, bottom: 20)
    /// Étendue minimale (un seul aéroport) : environ 60 km
    private static let minExtent = 600_000.0

    static func rect(for airports: [Airport], in viewport: Viewport) -> MKMapRect? {
        let size = viewport.size, insets = viewport.insets
        guard !airports.isEmpty, size.width > 120, size.height > 140 else { return nil }

        // échelles en unités de carte par point écran
        let world = MKMapSize.world.width
        let maxScale = min(world * 0.5 / (size.width + insets.leading + insets.trailing),
                           world * 0.535 / (size.height + insets.top + insets.bottom))

        let xs = airports.map { (value: $0.point.x, visits: $0.visits) }
        let allX = xs.map(\.value), allY = airports.map(\.point.y)
        let fits = allX.max()! - allX.min()! <= (size.width - 2 * comfortable.side) * maxScale
            && allY.max()! - allY.min()! <= (size.height - comfortable.top - comfortable.bottom) * maxScale
        let margins = fits ? comfortable : tight
        let innerWidth = size.width - 2 * margins.side, innerHeight = size.height - margins.top - margins.bottom

        let x = span(of: xs, length: innerWidth * maxScale, margin: 2 * margins.side * maxScale)
        let ys = airports.filter { x.contains($0.point.x) }.map { (value: $0.point.y, visits: $0.visits) }
        let y = span(of: ys, length: innerHeight * maxScale, margin: (margins.top + margins.bottom) * maxScale)

        let width = x.upperBound - x.lowerBound, height = y.upperBound - y.lowerBound
        let scale = min(maxScale, max(max(width, minExtent) / innerWidth, max(height, minExtent) / innerHeight))
        return MKMapRect(x: (x.lowerBound + x.upperBound - size.width * scale) / 2,
                         y: (y.lowerBound + y.upperBound - innerHeight * scale) / 2 - margins.top * scale,
                         width: size.width * scale, height: size.height * scale)
    }

    /// Intervalle à montrer sur un axe : tout si cela tient dans `length`, sinon la fenêtre la plus fréquentée,
    /// décalée pour laisser le moins de repères possible à cheval sur les bords (bande `margin`).
    private static func span(of items: [(value: Double, visits: Int)], length: Double, margin: Double) -> ClosedRange<Double> {
        let values = items.map(\.value)
        guard let low = values.min(), let high = values.max() else { return 0...0 }
        if high - low <= length { return low...high }

        func visits(from start: Double) -> Int {
            items.reduce(0) { $1.value >= start && $1.value <= start + length ? $0 + $1.visits : $0 }
        }
        let best = values.max { visits(from: $0) < visits(from: $1) } ?? low
        let last = values.filter { $0 <= best + length }.max() ?? best

        func cut(from start: Double) -> Int {
            let end = start + length
            return values.count { value in
                let before = value < start && value > start - margin
                let after = value > end && value < end + margin
                return before || after
            }
        }
        // du centrage exact vers les décalages extrêmes : à égalité, le plus centré l'emporte
        let slack = best + length - last, middle = best - slack / 2
        var starts: [Double] = []
        for step in 0...20 {
            let shift = slack / 2 * Double(step) / 20
            starts += [middle + shift, middle - shift]
        }
        let start = starts.min { cut(from: $0) < cut(from: $1) } ?? middle
        return start...(start + length)
    }
}

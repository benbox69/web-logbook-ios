import SwiftUI
import MapKit

struct FlightMapView: View {
    @Environment(FlightStore.self) private var store
    @Environment(AirportStore.self) private var airports

    @State private var period: StatsPeriod = .all
    @State private var position: MapCameraPosition = .automatic
    @State private var selected: String?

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

    private var allCodes: Set<String> { Set(visits.keys) }

    var body: some View {
        NavigationStack {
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
            .navigationTitle("Carte")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                Picker("Période", selection: $period) {
                    ForEach(StatsPeriod.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
            .safeAreaInset(edge: .bottom) { infoCard.padding(.horizontal).padding(.bottom, 8) }
            .task(id: allCodes) { await airports.resolve(allCodes) }
            .onChange(of: period) { position = .automatic; selected = nil }
        }
    }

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

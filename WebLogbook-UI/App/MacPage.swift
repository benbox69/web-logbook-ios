#if os(macOS)
import SwiftUI

// Pages Mac : les sections d'une `PageList` (des lignes de liste sur iOS) deviennent des cartes réparties en colonnes
// sur toute la largeur de la fenêtre. Les vues gardent le même contenu sur les deux plateformes.

struct MacPage<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            CardColumns {
                Group(sections: content) { sections in
                    ForEach(sections) { section in
                        MacSection(section: section)
                            .layoutValue(key: CardSpan.self, value: section.containerValues.desktopStyle.span)
                    }
                }
            }
            .padding(20)
        }
        .labeledContentStyle(SpreadLabeledContentStyle())
        .toggleStyle(SpreadToggleStyle())
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct MacSection: View {
    let section: SectionConfiguration

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !section.header.isEmpty {
                section.header.font(.headline).padding(.leading, 4)
            }
            switch section.containerValues.desktopStyle {
            case .card, .wide, .banner: card
            case .tiles: tiles
            case .bare: section.content
            }
            if !section.footer.isEmpty {
                section.footer.font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(section.content) { row in
                if row.id != section.content.first?.id { Divider().padding(.horizontal, 16) }
                row.frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 9)
            }
        }
        .padding(.vertical, 3)
        .macCard()
    }

    private var tiles: some View {
        TileGrid {
            ForEach(section.content) { row in
                row.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, 14)
                    .macCard()
            }
        }
    }
}

extension View {
    func macCard() -> some View {
        background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.07)))
    }
}

// MARK: - Colonnes

/// Nombre de colonnes occupées par une carte
nonisolated struct CardSpan: LayoutValueKey { static let defaultValue = 1 }

/// Range les cartes dans la colonne la moins remplie. Le nombre de colonnes suit la largeur ; les cartes larges (2
/// colonnes) passent en premier pour ne pas laisser de trou au-dessus d'elles.
nonisolated struct CardColumns: Layout {
    var minColumn: CGFloat = 340
    var maxColumns = 4
    var spacing: CGFloat = 18

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // le système sonde aussi avec une largeur nulle ou infinie
        let width = proposal.width.flatMap { $0.isFinite ? max($0, 1) : nil } ?? 900
        let height = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let spans = subviews.map { $0[CardSpan.self] }
        let wanted = spans.filter { $0 != .max }.reduce(0, +)
        let fitting = Int((width + spacing) / (minColumn + spacing))
        let count = max(1, min(maxColumns, fitting, max(1, wanted)))
        let column = max(1, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        var bottoms = [CGFloat](repeating: 0, count: count)
        var result = [CGRect](repeating: .zero, count: subviews.count)
        let order = subviews.indices.filter { spans[$0] == 2 } + subviews.indices.filter { spans[$0] != 2 }
        for i in order {
            let span = min(spans[i], count)
            let starts = 0...(count - span)
            let tops = starts.map { s in bottoms[s..<(s + span)].max() ?? 0 }
            let start = tops.indices.min { tops[$0] < tops[$1] } ?? 0
            let w = column * CGFloat(span) + spacing * CGFloat(span - 1)
            let h = subviews[i].sizeThatFits(ProposedViewSize(width: w, height: nil)).height
            result[i] = CGRect(x: CGFloat(start) * (column + spacing), y: tops[start], width: w, height: h)
            for c in start..<(start + span) { bottoms[c] = tops[start] + h + spacing }
        }
        return result
    }
}

/// Tuiles de même largeur, de même hauteur sur une rangée. Parmi les nombres de colonnes possibles, on retient celui
/// qui laisse le moins de cases vides (6 tuiles : 2 rangées de 3 plutôt que 5 + 1).
nonisolated struct TileGrid: Layout {
    var minTile: CGFloat = 300
    var spacing: CGFloat = 14

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? max($0, 1) : nil } ?? 900
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        guard !subviews.isEmpty else { return [] }
        let fitting = max(1, Int((width + spacing) / (minTile + spacing)))
        // une ou deux tuiles ne s'étirent pas sur toute la page
        let count = subviews.count < 3 ? min(3, fitting)
            : (max(1, (fitting + 1) / 2)...fitting).reversed().min { empty($0, subviews.count) < empty($1, subviews.count) } ?? fitting
        let tile = max(1, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
        var result: [CGRect] = []
        var y: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: count) {
            let row = start..<min(start + count, subviews.count)
            let height = row.map { subviews[$0].sizeThatFits(ProposedViewSize(width: tile, height: nil)).height }.max() ?? 0
            for i in row {
                result.append(CGRect(x: CGFloat(i - start) * (tile + spacing), y: y, width: tile, height: height))
            }
            y += height + spacing
        }
        return result
    }

    private func empty(_ columns: Int, _ items: Int) -> Int { (columns - items % columns) % columns }
}

// MARK: - Lignes

/// Intitulé à gauche, valeur à droite, comme dans une liste iOS
private struct SpreadLabeledContentStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            configuration.label
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
    }
}

private struct SpreadToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            Toggle("", isOn: configuration.$isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// Ligne ou tuile cliquable : flèche à droite, surbrillance au survol
struct RowLinkStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 10) {
            configuration.label.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .background {
            RoundedRectangle(cornerRadius: 8).fill(.primary.opacity(configuration.isPressed ? 0.10 : hovering ? 0.05 : 0))
                .padding(.horizontal, -10).padding(.vertical, -6)
        }
        .contentShape(Rectangle().inset(by: -9))
        .onHover { hovering = $0 }
    }
}
#endif

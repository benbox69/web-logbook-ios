import SwiftUI

// Petites API propres à iOS, sans effet sur macOS : le code des vues reste commun aux deux plateformes.
#if os(macOS)
enum NavigationBarTitleDisplayMode { case automatic, inline, large }

enum KeyboardTypeCompat { case URL, numbersAndPunctuation, decimalPad, numberPad, emailAddress, `default` }

struct TextInputAutocapitalization {
    static let never = TextInputAutocapitalization()
    static let characters = TextInputAutocapitalization()
    static let words = TextInputAutocapitalization()
    static let sentences = TextInputAutocapitalization()
}

extension ToolbarItemPlacement {
    static var topBarTrailing: ToolbarItemPlacement { .automatic }
    static var topBarLeading: ToolbarItemPlacement { .navigation }
}

extension View {
    func navigationBarTitleDisplayMode(_ mode: NavigationBarTitleDisplayMode) -> some View { self }
    func keyboardType(_ type: KeyboardTypeCompat) -> some View { self }
    func textInputAutocapitalization(_ value: TextInputAutocapitalization?) -> some View { self }
}
#endif

/// Présentation d'une section de `PageList` sur Mac (sans effet sur iOS)
enum DesktopSectionStyle {
    case card       // une carte dans une colonne
    case wide       // une carte sur deux colonnes
    case banner     // une carte sur toute la largeur
    case tiles      // toute la largeur, une tuile par ligne
    case bare       // toute la largeur, sans carte

    var span: Int {
        switch self { case .card: 1; case .wide: 2; case .banner, .tiles, .bare: .max }
    }
}

extension ContainerValues {
    @Entry var desktopStyle: DesktopSectionStyle = .card
}

extension View {
    func desktopSection(_ style: DesktopSectionStyle) -> some View {
        #if os(macOS)
        containerValue(\.desktopStyle, style)
        #else
        self
        #endif
    }

    /// Lien d'une `PageList` : flèche et survol sur Mac (iOS les fournit déjà)
    func desktopRowLink() -> some View {
        #if os(macOS)
        buttonStyle(RowLinkStyle())
        #else
        self
        #endif
    }
}

extension View {
    /// Taille confortable pour une feuille de formulaire sur Mac (sans effet sur iOS)
    func desktopSheetSize() -> some View {
        #if os(macOS)
        frame(minWidth: 540, idealWidth: 580, minHeight: 620, idealHeight: 760)
        #else
        self
        #endif
    }
}

/// Liste de page : une liste sur iOS, des cartes en colonnes sur Mac
struct PageList<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if os(macOS)
        MacPage { content }
        #else
        List { content }
        #endif
    }
}

extension View {
    /// Sur Mac, masque l'intitulé d'un sélecteur segmenté dont les segments se suffisent (sans effet sur iOS)
    func desktopLabelsHidden() -> some View {
        #if os(macOS)
        labelsHidden()
        #else
        self
        #endif
    }
}

extension View {
    /// Sur Mac, limite la largeur d'un contrôle, aligné à gauche (sans effet sur iOS)
    func desktopMaxWidth(_ width: CGFloat) -> some View {
        #if os(macOS)
        frame(maxWidth: width, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        #else
        self
        #endif
    }

    /// Sur Mac, agrandit le texte courant du contenu d'un écran ; les styles de `MacFonts.swift` agrandissent le reste
    /// (sans effet sur iOS)
    func desktopTextSize() -> some View {
        #if os(macOS)
        font(.system(size: 14))
        #else
        self
        #endif
    }
}

/// Cartes d'un écran : empilées sur iOS, réparties en colonnes sur Mac
struct CardStack<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        #if os(macOS)
        CardColumns(maxColumns: 3) { content }
        #else
        VStack(spacing: 16) { content }
        #endif
    }
}

extension View {
    /// Carte d'un `CardStack` qui occupe deux colonnes sur Mac (sans effet sur iOS)
    func desktopWideCard() -> some View {
        #if os(macOS)
        layoutValue(key: CardSpan.self, value: 2)
        #else
        self
        #endif
    }
}

extension View {
    /// Fond d'une carte : celui du système sur iOS, celui des pages en cartes sur Mac
    func cardBackground() -> some View {
        #if os(macOS)
        macCard()
        #else
        background(.background, in: RoundedRectangle(cornerRadius: 16))
        #endif
    }
}

extension View {
    /// Sur Mac, boutons et menus dessinés par la page, sans le cadre du système (sans effet sur iOS)
    func desktopPlainControls() -> some View {
        #if os(macOS)
        menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        #else
        self
        #endif
    }

    /// Hauteur du graphique des statistiques
    func desktopChartHeight() -> some View {
        #if os(macOS)
        frame(height: 300)
        #else
        frame(height: 200)
        #endif
    }
}

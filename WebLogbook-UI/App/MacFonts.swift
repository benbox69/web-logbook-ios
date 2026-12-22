#if os(macOS)
import SwiftUI

// Sur Mac, les styles de texte système sont plus petits que sur iPhone (le corps fait 13 pt, la légende 10 pt) alors que
// l'écran est plus grand. On redéfinit ici les styles utilisés par l'app : le code des vues reste le même sur iOS et macOS,
// où ces styles gardent leurs tailles habituelles.
extension Font {
    static var caption2: Font { .system(size: 11) }
    static var caption: Font { .system(size: 12) }
    static var footnote: Font { .system(size: 12) }
    static var subheadline: Font { .system(size: 13) }
    static var callout: Font { .system(size: 14) }
    static var headline: Font { .system(size: 15, weight: .semibold) }
}
#endif

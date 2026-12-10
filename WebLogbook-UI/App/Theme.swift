import SwiftUI
import UIKit

/// Palette inspirée de flylog : marine #0a0e1a, bleu #3d5afe, citron #a3ff5f.
/// En mode clair, le citron serait illisible sur blanc : on utilise un vert plus foncé de la même famille.
enum Theme {
    /// Fond des pages
    static let background = Color(light: 0xF4F6FB, dark: 0x0A0E1A)
    /// Réussi / à jour
    static let success = Color(light: 0x2E8B1E, dark: 0xA3FF5F)
    /// Avertissement et erreur : couleurs système (bon contraste dans les deux modes)
    static let warning = Color.orange
    static let danger = Color.red
}

extension Color {
    /// Couleur qui change avec le mode clair / sombre
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension View {
    /// Fond de page aux couleurs de l'app pour une liste ou un formulaire
    func themedPage() -> some View {
        scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
    }
}

/// Apparence choisie dans le profil
enum AppearancePreference: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self { case .system: String(localized: "Système"); case .light: String(localized: "Clair"); case .dark: String(localized: "Sombre") }
    }
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .dark: .dark }
    }
}

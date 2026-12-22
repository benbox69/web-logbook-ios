import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Palette inspirée de flylog : marine #0a0e1a, bleu #3d5afe, citron #a3ff5f.
/// En mode clair, le citron serait illisible sur blanc : on utilise un vert plus foncé de la même famille.
enum Theme {
    /// Fond des pages
    static let background = Color(light: 0xF4F6FB, dark: 0x0A0E1A)
    /// Fond des cartes sur Mac
    static let card = Color(light: 0xFFFFFF, dark: 0x151B2B)
    /// Fond des petits éléments posés sur la page (pastilles, tuiles) : celui du système sur iOS, celui des cartes sur Mac
    static var control: AnyShapeStyle {
        #if os(macOS)
        AnyShapeStyle(card)
        #else
        AnyShapeStyle(.background)
        #endif
    }
    /// Réussi / à jour
    static let success = Color(light: 0x2E8B1E, dark: 0xA3FF5F)
    /// Avertissement et erreur : couleurs système (bon contraste dans les deux modes)
    static let warning = Color.orange
    static let danger = Color.red
}

extension Color {
    /// Couleur qui change avec le mode clair / sombre
    init(light: UInt32, dark: UInt32) {
        func rgb(_ hex: UInt32) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255)
        }
        #if canImport(UIKit)
        self.init(UIColor { traits in
            let c = rgb(traits.userInterfaceStyle == .dark ? dark : light)
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #else
        self.init(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = rgb(isDark ? dark : light)
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
        #endif
    }
}

extension View {
    /// Fond de page aux couleurs de l'app pour une liste ou un formulaire
    func themedPage() -> some View {
        #if os(macOS)
        environment(\.defaultMinListRowHeight, 38).formStyle(.grouped).textFieldStyle(.roundedBorder).scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
        #else
        scrollContentBackground(.hidden).background(Theme.background.ignoresSafeArea())
        #endif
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

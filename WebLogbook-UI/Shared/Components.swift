import SwiftUI

/// Carte à titre, utilisée par les statistiques
struct Card<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Bandeau « lecture seule » quand la version du serveur n'a pas été validée
struct CompatibilityBanner: View {
    @Environment(Session.self) private var session

    var body: some View {
        if let message = session.compatibilityMessage {
            Label {
                Text(message).font(.footnote)
            } icon: {
                Image(systemName: "lock.fill")
            }
            .foregroundStyle(.orange)
        }
    }
}

/// Bandeau « hors ligne » : les données affichées viennent de la copie locale
struct OfflineBanner: View {
    let date: Date

    var body: some View {
        Label {
            Text("Hors ligne : données du \(date.formatted(.dateTime.day().month().year().hour().minute().locale(.current))). Consultation seule.")
                .font(.footnote)
        } icon: {
            Image(systemName: "icloud.slash")
        }
        .foregroundStyle(.orange)
    }
}


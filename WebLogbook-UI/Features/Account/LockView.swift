import SwiftUI

/// Écran affiché à la place du logbook tant que l'app est verrouillée (et en arrière-plan, pour masquer l'aperçu)
struct LockView: View {
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.fill").font(.system(size: 54)).foregroundStyle(.tint)
                Text("Logbook verrouillé").font(.title2.bold())
                if let message = lock.message {
                    Text(message).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center)
                }
                if lock.isLocked {
                    Button {
                        Task { await lock.unlock() }
                    } label: {
                        Label("Déverrouiller avec \(lock.methodName)", systemImage: "faceid").frame(maxWidth: 280)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                }
            }
            .padding()
        }
        // la demande s'affiche d'elle-même à l'ouverture ; si on annule, le bouton reste disponible
        .task(id: scenePhase) {
            if scenePhase == .active, lock.isLocked { await lock.unlock() }
        }
    }
}

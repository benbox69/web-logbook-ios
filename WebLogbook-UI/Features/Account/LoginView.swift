import SwiftUI

struct LoginView: View {
    @Environment(Session.self) private var session

    @State private var server = ""
    @State private var login = ""
    @State private var password = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    private enum Field { case server, login, password }
    @FocusState private var focus: Field?

    private var canSubmit: Bool { !server.trimmingCharacters(in: .whitespaces).isEmpty && !isConnecting }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Image(systemName: "airplane.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(.tint)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    Text("Connectez l'app à votre serveur web-logbook.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }

                Section("Serveur") {
                    TextField("logbook.exemple.fr", text: $server)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .server)
                        .submitLabel(.next)
                        .onSubmit { focus = .login }
                }

                Section {
                    TextField("Identifiant", text: $login)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .login)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }
                    SecureField("Mot de passe", text: $password)
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.go)
                        .onSubmit { Task { await submit() } }
                } header: {
                    Text("Compte")
                } footer: {
                    Text("Laissez vide si l'authentification est désactivée sur le serveur. HTTPS est utilisé par défaut ; HTTP n'est accepté que sur le réseau local.")
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            Spacer()
                            if isConnecting { ProgressView() } else { Text("Se connecter").bold() }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("Logbook")
            .themedPage()
            .onAppear {
                if server.isEmpty { server = session.serverURL }
                if login.isEmpty { login = session.username }
            }
        }
    }

    private func submit() async {
        guard canSubmit else { return }
        focus = nil
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }
        do {
            try await session.connect(server: server, login: login, password: password)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

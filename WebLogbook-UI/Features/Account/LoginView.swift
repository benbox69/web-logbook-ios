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
        #if os(macOS)
        macBody
        #else
        formBody
        #endif
    }

    #if !os(macOS)
    private var formBody: some View {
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
    #endif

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

#if os(macOS)

// MARK: - Mac : une carte de connexion centrée

extension LoginView {
    fileprivate var macBody: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            RadialGradient(colors: [Color.accentColor.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()

            VStack(spacing: 26) {
                VStack(spacing: 10) {
                    Image(systemName: "airplane.circle.fill")      // même logo que sur iOS
                        .font(.system(size: 80))
                        .foregroundStyle(.tint)
                    Text("Logbook").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Connectez l'app à votre serveur web-logbook.")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 16) {
                    macField("Serveur") {
                        TextField("logbook.exemple.fr", text: $server)
                            .focused($focus, equals: .server)
                            .onSubmit { focus = .login }
                    }
                    macField("Identifiant") {
                        TextField("Identifiant", text: $login)
                            .textContentType(.username)
                            .focused($focus, equals: .login)
                            .onSubmit { focus = .password }
                    }
                    macField("Mot de passe") {
                        SecureField("Mot de passe", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .onSubmit { Task { await submit() } }
                    }

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout).foregroundStyle(.red)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }

                    Button { Task { await submit() } } label: {
                        ZStack {
                            Text("Se connecter").fontWeight(.semibold).opacity(isConnecting ? 0 : 1)
                            if isConnecting { ProgressView().controlSize(.small) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
                    .padding(.top, 4)
                }

                Text("Laissez le mot de passe vide si l'authentification est désactivée sur le serveur. HTTPS est utilisé par défaut ; HTTP n'est accepté que sur le réseau local.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(36)
            .frame(width: 460)
            .background(.background.secondary.opacity(0.7), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.3), radius: 30, y: 12)
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
        .onAppear {
            if server.isEmpty { server = session.serverURL }
            if login.isEmpty { login = session.username }
            focus = server.isEmpty ? .server : .password
        }
    }

    private func macField<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            content()
        }
    }
}
#endif

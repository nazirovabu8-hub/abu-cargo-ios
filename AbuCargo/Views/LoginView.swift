import AuthenticationServices
import FirebaseAuth
import SwiftUI

/// Sign in with Apple (the iPhone's iCloud account) or with Google.
struct LoginView: View {
    @State private var busy = false
    @State private var nonce = ""
    @State private var toast: Toast?
    @State private var showEmail = false

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    LangPicker()
                }
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 120)
                    .padding(.top, 32)
                    .accessibilityHidden(true)
                Text(tr("login_title"))
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Brand.blueDark)
                    .multilineTextAlignment(.center)
                    .padding(.top, 32)
                Text(tr("login_sub"))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)

                SignInWithAppleButton(.signIn) { request in
                    nonce = AppleSignIn.randomNonce()
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = AppleSignIn.sha256(nonce)
                } onCompletion: { result in
                    Task { await apple(result) }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .disabled(busy)
                .padding(.top, 40)

                Text(tr("login_or")).font(.footnote).foregroundStyle(.secondary).padding(.vertical, 12)

                Button {
                    Task { await google() }
                } label: {
                    HStack(spacing: 10) {
                        if busy { ProgressView().tint(.white) } else { Image(systemName: "g.circle.fill") }
                        Text(tr("login_google")).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.roundedRectangle(radius: 12))
                .disabled(busy)

                Button(tr("login_email")) { showEmail = true }
                    .font(.subheadline)
                    .padding(.top, 16)
                    .disabled(busy)

                Link(tr("privacy"), destination: URL(string: "https://abu-cargo.web.app/privacy.html")!)
                    .font(.footnote)
                    .padding(.top, 28)
            }
            .padding(24)
            .frame(maxWidth: 420)
            .frame(maxWidth: .infinity)
        }
        .background(Color.white.ignoresSafeArea())
        .toast($toast)
        .sheet(isPresented: $showEmail) { EmailLoginSheet() }
    }

    @MainActor private func apple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            if (e as? ASAuthorizationError)?.code != .canceled { show(e) }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential else { return }
            busy = true
            defer { busy = false }
            do {
                AppleSignIn.rememberName(cred)
                try await Auth.auth().signIn(with: AppleSignIn.firebaseCredential(cred, nonce: nonce))
            } catch {
                show(error)
            }
        }
    }

    @MainActor private func google() async {
        busy = true
        defer { busy = false }
        do {
            try await GoogleLogin.signIn()
        } catch {
            // GIDSignIn error -5 = the user closed the window
            if (error as NSError).code != -5 { show(error) }
        }
    }

    @MainActor private func show(_ e: Error) {
        toast = Toast(text: "\(tr("error")): \(e.localizedDescription)", color: Brand.red)
    }
}

/// Email + password sign-in for accounts made by Abu Cargo (for example the
/// App Review demo account). There is no sign-up here: accounts are created
/// in the Firebase console.
struct EmailLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(tr("email"), text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(tr("password"), text: $password)
                        .textContentType(.password)
                } footer: {
                    Text(tr("email_hint"))
                }
                if let error {
                    Text(error).foregroundStyle(Brand.red).font(.footnote)
                }
                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text(tr("login_btn")).fontWeight(.semibold) }
                            Spacer()
                        }
                    }
                    .disabled(busy || email.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
                }
            }
            .navigationTitle(tr("login_email"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(tr("cancel")) { dismiss() }
                }
            }
        }
    }

    @MainActor private func signIn() async {
        busy = true
        error = nil
        defer { busy = false }
        do {
            try await Auth.auth().signIn(withEmail: email.trimmingCharacters(in: .whitespaces), password: password)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

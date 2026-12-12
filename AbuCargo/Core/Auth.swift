import AuthenticationServices
import CryptoKit
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import GoogleSignIn
import SwiftUI

// MARK: - Session: who is signed in and which screen to show

@MainActor
final class Session: ObservableObject {
    enum State: Equatable {
        case loading
        case signedOut
        case needsProfile
        case ready(AppUser)
        case failed(String)
    }

    @Published private(set) var state: State = .loading

    private var authHandle: AuthStateDidChangeListenerHandle?
    private var profileListener: ListenerRegistration?
    private var pushStarted = false

    init() {
        guard FirebaseApp.app() != nil else {
            state = .signedOut // unit tests: no Firebase
            return
        }
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in self?.userChanged(user) }
        }
    }

    private func userChanged(_ user: User?) {
        profileListener?.remove()
        profileListener = nil
        pushStarted = false
        guard let user else {
            state = .signedOut
            return
        }
        state = .loading
        profileListener = Repo.users.document(user.uid).addSnapshotListener { [weak self] snap, err in
            Task { @MainActor in
                guard let self else { return }
                if let err {
                    self.state = .failed(err.localizedDescription)
                    return
                }
                guard let snap, snap.exists, let data = snap.data() else {
                    self.state = .needsProfile
                    return
                }
                let me = AppUser(uid: snap.documentID, data: data)
                if !self.pushStarted {
                    self.pushStarted = true
                    if Lang.supported.contains(me.lang) { Lang.shared.set(me.lang) }
                    Push.register()
                }
                self.state = .ready(me)
            }
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
    }
}

// MARK: - Sign in with Apple (iCloud account)

enum AppleSignIn {
    /// Random string; its SHA-256 goes to Apple, the raw value to Firebase.
    static func randomNonce(length: Int = 32) -> String {
        let chars = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            for b in bytes where result.count < length && Int(b) < chars.count * (256 / chars.count) {
                result.append(chars[Int(b) % chars.count])
            }
        }
        return result
    }

    static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func firebaseCredential(_ apple: ASAuthorizationAppleIDCredential, nonce: String) throws -> AuthCredential {
        guard let data = apple.identityToken, let token = String(data: data, encoding: .utf8) else {
            throw NSError(domain: "AbuCargo", code: 1, userInfo: [NSLocalizedDescriptionKey: "Apple ID token missing"])
        }
        return OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: apple.fullName)
    }

    /// Apple sends the name only on the very first sign-in: keep it for the profile form.
    static func rememberName(_ apple: ASAuthorizationAppleIDCredential) {
        guard let n = apple.fullName else { return }
        let full = [n.givenName, n.familyName].compactMap { $0 }.joined(separator: " ")
        if !full.isEmpty { UserDefaults.standard.set(full, forKey: "apple_name") }
    }

    /// Asks Apple again (used before deleting the account).
    @MainActor
    static func authorize() async throws -> (ASAuthorizationAppleIDCredential, String) {
        let nonce = randomNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = []
        request.nonce = sha256(nonce)
        let delegate = AppleDelegate()
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = delegate
        controller.presentationContextProvider = delegate
        let cred: ASAuthorizationAppleIDCredential = try await withCheckedThrowingContinuation { c in
            delegate.continuation = c
            controller.performRequests()
        }
        withExtendedLifetime((delegate, controller)) {} // ASAuthorizationController keeps its delegate weakly
        return (cred, nonce)
    }

    private final class AppleDelegate: NSObject, ASAuthorizationControllerDelegate,
        ASAuthorizationControllerPresentationContextProviding {
        var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?

        func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
            UIApplication.shared.activeWindow ?? ASPresentationAnchor()
        }

        func authorizationController(controller: ASAuthorizationController,
                                     didCompleteWithAuthorization authorization: ASAuthorization) {
            if let c = authorization.credential as? ASAuthorizationAppleIDCredential {
                continuation?.resume(returning: c)
            } else {
                continuation?.resume(throwing: NSError(domain: "AbuCargo", code: 2))
            }
            continuation = nil
        }

        func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }
}

// MARK: - Google (same Google accounts as on Android)

enum GoogleLogin {
    @MainActor
    static func credential() async throws -> AuthCredential {
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            throw NSError(domain: "AbuCargo", code: 3, userInfo: [NSLocalizedDescriptionKey: "Google clientID missing in GoogleService-Info.plist"])
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        guard let root = UIApplication.shared.activeWindow?.rootViewController?.topMost else {
            throw NSError(domain: "AbuCargo", code: 4)
        }
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: root)
        guard let idToken = result.user.idToken?.tokenString else {
            throw NSError(domain: "AbuCargo", code: 5, userInfo: [NSLocalizedDescriptionKey: "Google ID token missing"])
        }
        return GoogleAuthProvider.credential(withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
    }

    @MainActor
    static func signIn() async throws {
        let cred = try await credential()
        try await Auth.auth().signIn(with: cred)
    }
}

// MARK: - Account deletion (App Store rule 5.1.1(v))

enum AccountDeletion {
    /// Confirms the sign-in again, deletes the profile and the login.
    /// For Apple accounts the Apple token is revoked too, as Apple requires.
    @MainActor
    static func run(_ me: AppUser) async throws {
        guard let user = Auth.auth().currentUser else { throw RepoError.notSignedIn }
        let providers = user.providerData.map(\.providerID)
        if providers.contains("apple.com") {
            let (apple, nonce) = try await AppleSignIn.authorize()
            try await user.reauthenticate(with: AppleSignIn.firebaseCredential(apple, nonce: nonce))
            if let codeData = apple.authorizationCode, let code = String(data: codeData, encoding: .utf8) {
                try? await Auth.auth().revokeToken(withAuthorizationCode: code)
            }
        } else if providers.contains("google.com") {
            try await user.reauthenticate(with: GoogleLogin.credential())
        } else if let last = user.metadata.lastSignInDate, Date().timeIntervalSince(last) > 4 * 60 {
            // Email account: Firebase deletes only after a recent sign-in.
            // Stop before any data is removed and ask to sign in again.
            throw NSError(domain: "AbuCargo", code: 6, userInfo: [NSLocalizedDescriptionKey: tr("relogin")])
        }
        try await Repo.deleteProfileData(me)
        try await user.delete()
        GIDSignIn.sharedInstance.signOut()
        UserDefaults.standard.removeObject(forKey: "apple_name")
    }
}

// MARK: - UIKit helpers

extension UIApplication {
    var activeWindow: UIWindow? {
        connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}

extension UIViewController {
    var topMost: UIViewController {
        presentedViewController?.topMost ?? self
    }
}

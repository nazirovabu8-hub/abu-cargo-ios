import FirebaseAuth
import SwiftUI

/// First visit: name + phone → client code (ABU4433).
struct ProfileSetupView: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var lang: Lang
    @State private var name = Auth.auth().currentUser?.displayName
        ?? UserDefaults.standard.string(forKey: "apple_name") ?? ""
    @State private var phone = "+7"
    @State private var busy = false
    @State private var tried = false
    @State private var toast: Toast?

    private var nameOk: Bool { name.trimmingCharacters(in: .whitespaces).count >= 2 }
    private var phoneOk: Bool { digitsOnly(phone).count >= 10 }

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("language")) {
                    LangPicker().frame(maxWidth: .infinity)
                }
                Section {
                    TextField(tr("name"), text: $name)
                        .textContentType(.name)
                        .autocorrectionDisabled()
                    if tried && !nameOk { Text(tr("required")).font(.caption).foregroundStyle(Brand.red) }
                    TextField(tr("phone"), text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                    if tried && !phoneOk { Text(tr("required")).font(.caption).foregroundStyle(Brand.red) }
                }
                if nameOk && phoneOk {
                    Section {
                        HStack {
                            Image(systemName: "person.text.rectangle")
                            Text(tr("client_code"))
                            Spacer()
                            Text(baseClientCode(name: name, phone: phone))
                                .font(.system(size: 20, weight: .heavy))
                        }
                        .foregroundStyle(Brand.blueDark)
                        .listRowBackground(Brand.blueSoft)
                    }
                }
                Section {
                    Button {
                        Task { await save() }
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text(tr("continue")).fontWeight(.semibold) }
                            Spacer()
                        }
                    }
                    .disabled(busy)
                }
            }
            .navigationTitle(tr("profile_title"))
            .toolbar {
                Button { session.signOut() } label: { Image(systemName: "rectangle.portrait.and.arrow.right") }
                    .accessibilityLabel(tr("logout"))
            }
        }
        .toast($toast)
    }

    @MainActor private func save() async {
        tried = true
        guard nameOk, phoneOk else { return }
        busy = true
        do {
            try await Repo.createProfile(name: name, phone: phone, lang: lang.code)
            // Session sees the new profile and opens the app.
        } catch {
            toast = Toast(text: "\(tr("error")): \(error.localizedDescription)", color: Brand.red)
            busy = false
        }
    }
}

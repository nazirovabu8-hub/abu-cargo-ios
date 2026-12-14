import CoreImage.CIFilterBuiltins
import SwiftUI

// MARK: - My code (QR)

struct QrView: View {
    let me: AppUser
    @State private var toast: Toast?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Text(tr("qr_title")).font(.system(size: 18))
                Text(me.code)
                    .font(.system(size: 40, weight: .black))
                    .kerning(2)
                    .foregroundStyle(Brand.blueDark)
                    .textSelection(.enabled)
                    .onLongPressGesture {
                        UIPasteboard.general.string = me.code
                        toast = Toast(text: tr("copied"))
                    }
                if let img = qrImage(me.code) {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 240, height: 240)
                        .padding(16)
                        .background(Color.white)
                        .accessibilityLabel(me.code)
                }
                Text(tr("qr_hint")).multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .toast($toast)
    }

    private func qrImage(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage,
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Calculator

struct CalcView: View {
    let settings: AppSettings
    @State private var kgText = ""
    @FocusState private var focused: Bool

    var body: some View {
        let kg = Double(kgText.replacingOccurrences(of: ",", with: ".")) ?? 0
        let price = kg * Double(settings.pricePerKg)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(tr("calc_rate", ["p": money(settings.pricePerKg)]))
                    .font(.system(size: 16, weight: .semibold))
                HStack {
                    TextField(tr("calc_kg"), text: $kgText)
                        .keyboardType(.decimalPad)
                        .focused($focused)
                    Text("кг").foregroundStyle(.secondary)
                }
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Brand.line))
                VStack(spacing: 8) {
                    Text(tr("calc_result"))
                    Text("\(money(price)) ₸")
                        .font(.system(size: 36, weight: .black))
                        .foregroundStyle(Brand.blueDark)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .card()
                .padding(.top, 8)
                Text(tr("calc_note")).foregroundStyle(.secondary)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("ok")) { focused = false }
            }
        }
    }
}

// MARK: - Profile

struct ProfileView: View {
    let me: AppUser
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var store: ClientStore
    @State private var askDelete = false
    @State private var deleting = false
    @State private var toast: Toast?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(Brand.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(me.name).font(.headline)
                        Text(me.phone).font(.subheadline).foregroundStyle(.secondary)
                        if !me.email.isEmpty {
                            Text(me.email).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                .padding(.vertical, 4)
                HStack {
                    Label(tr("client_code"), systemImage: "person.text.rectangle")
                    Spacer()
                    Text(me.code).font(.system(size: 18, weight: .bold))
                }
            }
            Section {
                HStack {
                    Label(tr("language"), systemImage: "globe")
                    Spacer()
                    LangPicker { c in Task { await Repo.updateLang(c) } }
                }
                if !store.settings.whatsapp.isEmpty {
                    Button { openWhatsApp(store.settings.whatsapp) } label: {
                        Label(tr("whatsapp"), systemImage: "bubble.left.and.bubble.right.fill")
                            .foregroundStyle(Brand.green)
                    }
                }
                Link(destination: URL(string: "https://abu-cargo.web.app/privacy.html")!) {
                    Label(tr("privacy"), systemImage: "hand.raised")
                }
            }
            if me.isStaff {
                // Staff work in the web panel; it opens in the browser.
                Section {
                    Link(destination: URL(string: "https://abu-cargo.web.app")!) {
                        Label(tr("admin_panel"), systemImage: "person.badge.key")
                    }
                }
            }
            Section {
                Button(role: .destructive) { session.signOut() } label: {
                    Label(tr("logout"), systemImage: "rectangle.portrait.and.arrow.right")
                }
            }
            if !me.isStaff {
                Section {
                    Button(role: .destructive) { askDelete = true } label: {
                        HStack {
                            Label(tr("del_account"), systemImage: "trash")
                            if deleting { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(deleting)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .confirmationDialog(tr("del_q"), isPresented: $askDelete, titleVisibility: .visible) {
            Button(tr("del_account"), role: .destructive) { Task { await deleteAccount() } }
            Button(tr("cancel"), role: .cancel) {}
        }
        .toast($toast)
    }

    @MainActor private func deleteAccount() async {
        deleting = true
        defer { deleting = false }
        do {
            try await AccountDeletion.run(me)
        } catch {
            toast = Toast(text: "\(tr("error")): \(error.localizedDescription)", color: Brand.red)
        }
    }
}

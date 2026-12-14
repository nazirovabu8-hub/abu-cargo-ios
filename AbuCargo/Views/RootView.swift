import SwiftUI

/// Login → profile form → staff panel (assistant, admin) or client app.
struct RootView: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var store: ClientStore

    var body: some View {
        Group {
            switch session.state {
            case .loading:
                LoadingView()
            case .signedOut:
                LoginView()
            case .needsProfile:
                ProfileSetupView()
            case .failed(let msg):
                ErrorView(message: msg)
            case .ready(let me):
                Group {
                    if me.isStaff && !store.clientView {
                        StaffHomeView(me: me)
                    } else {
                        MainTabView(me: me)
                    }
                }
                .task(id: me.uid) { store.start(uid: me.uid) }
            }
        }
        .task(id: session.state == .signedOut) {
            if session.state == .signedOut {
                store.stop()
                store.tab = 0
                store.clientView = false
            }
        }
    }
}

struct LoadingView: View {
    var body: some View {
        ZStack {
            Brand.bg.ignoresSafeArea()
            ProgressView().controlSize(.large)
        }
    }
}

struct ErrorView: View {
    @EnvironmentObject private var session: Session
    let message: String

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle").font(.system(size: 44)).foregroundStyle(Brand.red)
            Text("\(tr("error")): \(message)").multilineTextAlignment(.center)
            Button(tr("logout")) { session.signOut() }.buttonStyle(.bordered)
        }
        .padding(24)
    }
}

/// RU / UZ / KK switch.
struct LangPicker: View {
    @EnvironmentObject private var lang: Lang
    var onChange: ((String) -> Void)? = nil

    var body: some View {
        Picker(tr("language"), selection: Binding(
            get: { lang.code },
            set: { c in
                lang.set(c)
                onChange?(c)
            }
        )) {
            ForEach(Lang.supported, id: \.self) { Text($0.uppercased()).tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 200)
    }
}

import SwiftUI

struct MainTabView: View {
    let me: AppUser
    @EnvironmentObject private var store: ClientStore

    var body: some View {
        TabView(selection: $store.tab) {
            TracksView(me: me)
                .tabItem { Label(tr("tab_tracks"), systemImage: "shippingbox") }
                .tag(0)
            page(tr("tab_qr")) { QrView(me: me) }
                .tabItem { Label(tr("tab_qr"), systemImage: "qrcode") }
                .tag(1)
            page(tr("tab_calc")) { CalcView(settings: store.settings) }
                .tabItem { Label(tr("tab_calc"), systemImage: "function") }
                .tag(2)
            page(tr("tab_profile")) { ProfileView(me: me) }
                .tabItem { Label(tr("tab_profile"), systemImage: "person") }
                .tag(3)
        }
    }

    /// Blue title bar like on Android, with the WhatsApp button.
    private func page<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        NavigationStack {
            content()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Brand.bg)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Brand.blue, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .toolbar {
                    if !store.settings.whatsapp.isEmpty {
                        Button { openWhatsApp(store.settings.whatsapp) } label: {
                            Image(systemName: "bubble.left.and.bubble.right")
                        }
                        .accessibilityLabel(tr("whatsapp"))
                    }
                }
        }
    }
}

import SwiftUI

/// One section of the staff panel. The order is the same as on Android.
enum StaffPage: String, CaseIterable, Identifiable {
    case scan, weigh, pickup, unclaimed // assistant and admin
    case upload, batches, overdue, paid, cash, clients, stats, ads, settings // admin only

    var id: String { rawValue }
    var title: String { tr("s_\(rawValue)") }

    static let work: [StaffPage] = [.scan, .weigh, .pickup, .unclaimed]
    static let management: [StaffPage] = [
        .upload, .batches, .overdue, .paid, .cash, .clients, .stats, .ads, .settings,
    ]

    /// What each role sees. Firestore rules check the same on the server.
    static func pages(for role: Role) -> [StaffPage] {
        switch role {
        case .client: return []
        case .assistant: return work
        case .admin: return work + management
        }
    }

    var icon: String {
        switch self {
        case .scan: return "barcode.viewfinder"
        case .weigh: return "scalemass"
        case .pickup: return "shippingbox"
        case .unclaimed: return "questionmark.circle"
        case .upload: return "square.and.arrow.up"
        case .batches: return "list.bullet.rectangle"
        case .overdue: return "clock.badge.exclamationmark"
        case .paid: return "creditcard"
        case .cash: return "banknote"
        case .clients: return "person.2"
        case .stats: return "chart.bar"
        case .ads: return "megaphone"
        case .settings: return "gearshape"
        }
    }
}

/// Panel of the assistant and the admin.
struct StaffHomeView: View {
    let me: AppUser
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var store: ClientStore

    private var pages: [StaffPage] { StaffPage.pages(for: me.role) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "person.badge.key.fill").font(.system(size: 30)).foregroundStyle(Brand.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(me.name).font(.headline)
                            Text("\(tr("role_" + me.role.rawValue)) · \(me.code)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                Section { rows(pages.filter { StaffPage.work.contains($0) }) }
                if me.isAdmin {
                    Section(tr("role_admin")) { rows(pages.filter { StaffPage.management.contains($0) }) }
                }
                Section {
                    HStack {
                        Label(tr("language"), systemImage: "globe")
                        Spacer()
                        LangPicker { c in Task { await Repo.updateLang(c) } }
                    }
                    Button { store.clientView = true } label: {
                        Label(tr("client_app"), systemImage: "iphone")
                    }
                    Button(role: .destructive) { session.signOut() } label: {
                        Label(tr("logout"), systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .staffBar(tr("staff_panel"))
        }
    }

    private func rows(_ pages: [StaffPage]) -> some View {
        ForEach(pages) { p in
            NavigationLink {
                screen(p)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Brand.bg)
                    .staffBar(p.title)
            } label: {
                Label(p.title, systemImage: p.icon).padding(.vertical, 5)
            }
        }
    }

    @ViewBuilder private func screen(_ p: StaffPage) -> some View {
        switch p {
        case .scan, .weigh, .pickup, .unclaimed: workScreen(p)
        default: adminScreen(p)
        }
    }

    @ViewBuilder private func workScreen(_ p: StaffPage) -> some View {
        switch p {
        case .scan: ScanView()
        case .weigh: WeighView()
        case .pickup: PickupView()
        default: UnclaimedView()
        }
    }

    @ViewBuilder private func adminScreen(_ p: StaffPage) -> some View {
        switch p {
        case .upload: UploadView()
        case .batches: BatchesView()
        case .overdue: OverdueView()
        case .paid: PaidView()
        case .cash: CashView()
        case .clients: ClientsView(me: me)
        case .stats: StatsView()
        case .ads: AdsAdminView()
        default: StaffSettingsView(settings: store.settings)
        }
    }
}

extension View {
    /// Blue title bar like on Android.
    func staffBar(_ title: String) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Brand.blue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

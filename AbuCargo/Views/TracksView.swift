import SwiftUI

/// "Мои товары": blue header, ads, list of the client's parcels.
struct TracksView: View {
    let me: AppUser
    @EnvironmentObject private var store: ClientStore
    @State private var adding = false
    @State private var newCode = ""
    @State private var toast: Toast?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                ScrollView {
                    LazyVStack(spacing: 12) {
                        AdPanel(ads: store.ads)
                        content
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 96)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                }
                .refreshable { try? await Task.sleep(nanoseconds: 400_000_000) }
            }
            .background(Brand.bg)
            .overlay(alignment: .bottomTrailing) { addButton }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Track.self) { TrackDetailView(code: $0.code) }
            .alert(tr("add_track"), isPresented: $adding) {
                TextField(tr("track_hint"), text: $newCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button(tr("cancel"), role: .cancel) { newCode = "" }
                Button(tr("add_track")) { Task { await add() } }
            }
            .toast($toast)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(tr("tab_tracks")).font(.system(size: 26, weight: .semibold))
            Text(store.tracks == nil ? " " : inTransitText(store.activeCount))
                .font(.system(size: 14))
                .foregroundStyle(Brand.headerSub)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 18)
        .background(Brand.blue.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder private var content: some View {
        if let err = store.error, store.tracks == nil {
            EmptyStateView(text: "\(tr("error")): \(err)", icon: "exclamationmark.triangle")
        } else if store.tracks == nil {
            ProgressView().padding(.top, 60)
        } else if store.sortedTracks.isEmpty {
            EmptyStateView(text: tr("no_tracks"), icon: "shippingbox")
        } else {
            ForEach(store.sortedTracks) { t in
                NavigationLink(value: t) {
                    TrackCard(t: t, pkg: t.packageId.flatMap { store.packages[$0] })
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var addButton: some View {
        Button {
            newCode = ""
            adding = true
        } label: {
            Label(tr("add_track"), systemImage: "plus")
                .font(.system(size: 16, weight: .semibold))
                .padding(.horizontal, 20)
                .frame(height: 56)
                .background(Brand.blueSoft, in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(Brand.blueDark)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
        .padding(16)
    }

    @MainActor private func add() async {
        let code = newCode
        newCode = ""
        guard !code.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            switch try await Repo.addTrack(code, me: me) {
            case .added, .claimed: toast = Toast(text: tr("track_added"), color: Brand.green)
            case .alreadyMine: toast = Toast(text: tr("track_mine"))
            case .ownedByOther: toast = Toast(text: tr("track_other"), color: Brand.red)
            case .invalid: toast = Toast(text: tr("track_invalid"), color: Brand.red)
            }
        } catch {
            toast = Toast(text: "\(tr("error")): \(error.localizedDescription)", color: Brand.red)
        }
    }
}

extension Track: Hashable {
    func hash(into h: inout Hasher) { h.combine(code) }
}

struct EmptyStateView: View {
    let text: String
    var icon = "tray"
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 52)).foregroundStyle(.black.opacity(0.25))
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .padding(32)
        .padding(.top, 40)
        .frame(maxWidth: .infinity)
    }
}

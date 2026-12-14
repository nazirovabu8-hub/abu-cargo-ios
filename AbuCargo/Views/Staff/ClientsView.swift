import FirebaseFirestore
import SwiftUI

// MARK: - Clients (admin)

struct ClientsView: View {
    let me: AppUser
    @State private var query = ""
    @State private var page: [AppUser] = []
    @State private var cursor: DocumentSnapshot?
    @State private var hasMore = true
    @State private var results: [AppUser]? // nil = not searching
    @State private var foundTrack: Track?
    @State private var total: Int?
    @State private var loading = false
    @State private var toast: Toast?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                SearchField(text: $query, prompt: "\(tr("search")): ABU4433, +7 777…") { Task { await search() } }
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                if let t = foundTrack {
                    TrackRow(track: t, detail: [ownerText(t), t.batch ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                }
                if let results, results.isEmpty, foundTrack == nil, !loading {
                    EmptyStateView(text: tr("client_not_found"), icon: "person.crop.circle.badge.questionmark")
                }
                ForEach(results ?? page) { u in
                    NavigationLink { ClientDetailsView(client: u, me: me) { role in changed(u, role) } } label: { row(u) }
                        .buttonStyle(.plain)
                }
                if loading {
                    ProgressView().padding().frame(maxWidth: .infinity)
                } else if results == nil && hasMore && !page.isEmpty {
                    Button(tr("show_more")) { Task { await loadMore() } }
                        .buttonStyle(.bordered).frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: query) { q in
            if q.isEmpty {
                results = nil
                foundTrack = nil
            }
        }
        .task {
            guard page.isEmpty else { return }
            await loadMore()
            total = try? await Repo.count(Repo.users)
        }
        .toast($toast)
    }

    private var summary: String {
        if let results { return "\(tr("search")): \(results.count)" }
        return "\(tr("stats_clients")): \(total.map { String($0) } ?? "…")"
    }

    private func row(_ u: AppUser) -> some View {
        HStack(spacing: 12) {
            Text(u.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())
                .font(.headline).foregroundStyle(Brand.blueDark)
                .frame(width: 40, height: 40).background(Brand.blueSoft, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("\(u.code) · \(u.name)").font(.subheadline.weight(.semibold))
                Text([u.phone, u.email].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer()
            if u.isStaff {
                Text(tr("role_" + u.role.rawValue)).font(.caption.bold()).foregroundStyle(Brand.blue)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
        }
        .padding(12)
        .card()
        .contentShape(Rectangle())
    }

    /// Shows a new role in the list without loading it again.
    private func changed(_ u: AppUser, _ role: Role) {
        let new = u.with(role: role)
        page = page.map { $0.uid == u.uid ? new : $0 }
        results = results?.map { $0.uid == u.uid ? new : $0 }
    }

    @MainActor private func loadMore() async {
        guard !loading, hasMore else { return }
        loading = true
        defer { loading = false }
        do {
            let r = try await Repo.clientsPage(after: cursor)
            page += r.list
            cursor = r.cursor
            hasMore = r.cursor != nil
        } catch {
            toast = .fail(error)
        }
    }

    @MainActor private func search() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let clients = try await Repo.searchClients(q)
            // also finds a parcel by its track code
            var track: Track?
            if clients.isEmpty { track = try await Repo.findTrack(q) }
            results = clients
            foundTrack = track
        } catch {
            toast = .fail(error)
        }
    }
}

struct ClientDetailsView: View {
    let client: AppUser
    let me: AppUser
    let onRole: (Role) -> Void
    @State private var role: Role
    @State private var tracks: [Track]?
    @State private var question: Question?
    @State private var toast: Toast?

    init(client: AppUser, me: AppUser, onRole: @escaping (Role) -> Void) {
        self.client = client
        self.me = me
        self.onRole = onRole
        _role = State(initialValue: client.role)
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(client.name).font(.headline)
                        Text(client.phone).textSelection(.enabled)
                        Text(client.email).font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !client.phone.isEmpty {
                        Button { openWhatsApp(client.phone) } label: {
                            Image(systemName: "bubble.left.and.bubble.right.fill").font(.title2)
                                .foregroundStyle(Brand.green)
                        }
                        .accessibilityLabel(tr("whatsapp"))
                    }
                }
                .padding(14)
                .card()
                if client.uid != me.uid { rolePicker }
                if let tracks {
                    ForEach(tracks) { t in TrackRow(track: t, detail: t.batch ?? "") }
                } else {
                    ProgressView().padding().frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .background(Brand.bg)
        .staffBar(client.code)
        .task {
            do { tracks = try await Repo.tracksOfOwner(client.uid) } catch {
                tracks = []
                toast = .fail(error)
            }
        }
        .question($question)
        .toast($toast)
    }

    /// The admin makes a client an assistant or an admin here.
    private var rolePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("role")).font(.subheadline)
            Picker("", selection: Binding(get: { role }, set: { ask($0) })) {
                ForEach(Role.allCases, id: \.self) { r in Text(tr("role_" + r.rawValue)).tag(r) }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .card()
    }

    private func ask(_ new: Role) {
        guard new != role else { return }
        question = Question(text: "\(client.code) · \(client.name)\n\(tr("role")): \(tr("role_" + new.rawValue))?") {
            do {
                try await Repo.setRole(client.uid, new)
                role = new
                onRole(new)
                toast = .ok(tr("saved"))
            } catch {
                toast = .fail(error)
            }
        }
    }
}

// MARK: - Settings (admin)

struct StaffSettingsView: View {
    @State private var price: String
    @State private var whatsapp: String
    @State private var hold: String
    @State private var busy = false
    @State private var toast: Toast?

    init(settings: AppSettings) {
        _price = State(initialValue: "\(settings.pricePerKg)")
        _whatsapp = State(initialValue: settings.whatsapp)
        _hold = State(initialValue: "\(settings.holdDays)")
    }

    private var valid: AppSettings? {
        guard let p = Int(digitsOnly(price)), p > 0, let h = Int(digitsOnly(hold)), h > 0 else { return nil }
        var s = AppSettings()
        s.pricePerKg = p
        s.whatsapp = whatsapp.trimmingCharacters(in: .whitespaces)
        s.holdDays = h
        return s
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                LabeledField(label: tr("set_price"), text: $price, keyboard: .numberPad)
                LabeledField(label: tr("set_whatsapp"), text: $whatsapp, keyboard: .phonePad)
                LabeledField(label: tr("set_hold"), text: $hold, keyboard: .numberPad)
                Button(tr("save")) { save() }
                    .buttonStyle(BigButtonStyle())
                    .disabled(busy || valid == nil)
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .toast($toast)
    }

    private func save() {
        guard let s = valid else { return }
        hideKeyboard()
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                try await Repo.saveSettings(s)
                toast = .ok(tr("saved"))
            } catch {
                toast = .fail(error)
            }
        }
    }
}

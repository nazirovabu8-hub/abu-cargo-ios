import SwiftUI

/// Handing goods over: find the client by QR, code or parcel barcode, take the
/// money (or see that it is paid) and close the packages.
struct PickupView: View {
    @EnvironmentObject private var store: ClientStore
    @StateObject private var ready = LiveQuery<Package>()
    @State private var text = ""
    @State private var filter = ""
    @State private var client: AppUser?
    @State private var packages: [Package] = []
    @State private var busy = false
    @State private var camera = false
    @State private var question: Question?
    @State private var toast: Toast?

    private var kg: Double { packages.reduce(0) { $0 + $1.kg } }
    private var due: Int { packages.filter { !$0.isPaid }.reduce(0) { $0 + $1.price } }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { camera = true } label: { Label(tr("cam_scan"), systemImage: "camera.fill") }
                        .buttonStyle(BigButtonStyle())
                        .id("top")
                    HStack {
                        Image(systemName: "qrcode").foregroundStyle(.secondary)
                        TextField(tr("pickup_hint"), text: $text)
                            .font(.system(size: 18))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.characters)
                            .submitLabel(.search)
                            .onSubmit {
                                let code = text
                                text = ""
                                Task { await find(code) }
                            }
                        if busy { ProgressView() }
                    }
                    .fieldBox()
                    if let client { clientCard(client) }
                    Text("\(tr("stats_ready")):").font(.headline).padding(.top, 8)
                    SearchField(text: $filter)
                    LiveContent(query: ready) { all in
                        LazyVStack(spacing: 8) {
                            ForEach(filtered(all)) { p in
                                Button {
                                    withAnimation { scroll.scrollTo("top", anchor: .top) }
                                    Task { await find(p.ownerCode) }
                                } label: {
                                    readyRow(p)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { ready.listen(Repo.readyQuery) { Package(id: $0, data: $1) } }
        .fullScreenCover(isPresented: $camera) {
            CameraScannerView(title: tr("s_pickup")) { code in
                await find(code)
                return nil // one code, then close the camera
            }
        }
        .question($question)
        .toast($toast)
    }

    private func filtered(_ all: [Package]) -> [Package] {
        let q = filter.trimmingCharacters(in: .whitespaces).uppercased()
        return all.filter { q.isEmpty || "\($0.ownerCode) \($0.ownerName)".uppercased().contains(q) }
            .sorted { $0.ownerCode < $1.ownerCode }
    }

    private func readyRow(_ p: Package) -> some View {
        let late = p.isOverdue(holdDays: store.settings.holdDays)
        let price = p.isPaid ? tr("paid") : "\(money(p.price)) ₸"
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(p.ownerCode) · \(p.ownerName)").font(.subheadline.weight(.medium)).lineLimit(1)
                Text("№\(p.listNo) · \(tr("w_place")): \(p.placeText) · \(kgStr(p.kg)) кг · \(price)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(tr("days_n", ["n": p.daysWaiting()])).font(.subheadline).foregroundStyle(late ? Brand.red : Brand.text)
        }
        .padding(12)
        .card()
    }

    private func clientCard(_ c: AppUser) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(c.code) · \(c.name)").font(.title2.weight(.black))
            Text(c.phone)
            Divider()
            if packages.isEmpty {
                Text(tr("pickup_none")).font(.headline).foregroundStyle(Brand.red)
            } else {
                ForEach(packages) { p in packageRow(p) }
                Divider()
                Text(due == 0 ? tr("paid_zero") : tr("pickup_total", ["kg": kgStr(kg), "price": money(due)]))
                    .font(.title.weight(.black))
                    .foregroundStyle(due == 0 ? Brand.green : Brand.blueDark)
                if due > 0 {
                    Button { askPaid(c, paid: true) } label: { Label(tr("pay_remote"), systemImage: "iphone") }
                        .buttonStyle(BigButtonStyle(outlined: true))
                }
                Button { Task { await issue(c) } } label: {
                    Label(due == 0 ? tr("pickup_done") : tr("pickup_confirm"),
                          systemImage: due == 0 ? "checkmark" : "banknote")
                }
                .buttonStyle(BigButtonStyle(color: Brand.green))
                if packages.contains(where: { $0.isPaid }) {
                    Button(tr("pay_undo")) { askPaid(c, paid: false) }.frame(maxWidth: .infinity)
                }
            }
        }
        .disabled(busy)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
    }

    private func packageRow(_ p: Package) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text("№\(p.listNo) · \(tr("w_place")): \(p.placeText) · \(kgStr(p.kg)) кг · \(money(p.price)) ₸")
                    .fontWeight(.semibold)
                Spacer()
                if p.isPaid { Text(tr("paid")).font(.caption.bold()).foregroundStyle(Brand.green) }
            }
            Text(p.tracks.joined(separator: ", ")).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
            Text(dateStr(p.readyAt)).font(.caption).foregroundStyle(.secondary)
        }
    }

    @MainActor private func find(_ code: String) async {
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !busy else { return }
        hideKeyboard()
        busy = true
        defer { busy = false }
        do {
            var u = try await Repo.findClient(code: code)
            // Not a client code? Maybe a parcel barcode was scanned: open its owner.
            if u == nil, let owner = try await Repo.findTrack(code)?.owner { u = try await Repo.user(owner) }
            guard let u else {
                client = nil
                packages = []
                toast = .bad(tr("client_not_found"))
                return
            }
            let list = try await Repo.readyPackages(of: u.uid)
            client = u
            packages = list
        } catch {
            toast = .fail(error)
        }
    }

    @MainActor private func issue(_ c: AppUser) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await Repo.issue(packages)
            toast = .ok("\(tr("pickup_done")): \(c.code)")
            client = nil
            packages = []
        } catch {
            toast = .fail(error)
        }
    }

    /// Remote payment: goods stay in the warehouse, the client gets a push.
    private func askPaid(_ c: AppUser, paid: Bool) {
        let list = packages.filter { $0.isPaid != paid }
        guard !list.isEmpty else { return }
        let sum = list.reduce(0) { $0 + $1.price }
        let q = paid ? tr("pay_q", ["sum": money(sum), "c": c.code]) : tr("pay_undo_q", ["c": c.code])
        question = Question(text: q) { await setPaid(list, c, paid: paid) }
    }

    @MainActor private func setPaid(_ list: [Package], _ c: AppUser, paid: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if paid { try await Repo.markPaid(list) } else { try await Repo.unmarkPaid(list) }
            packages = try await Repo.readyPackages(of: c.uid)
            toast = .ok(paid ? tr("pay_done", ["c": c.code]) : tr("saved"))
        } catch {
            toast = .fail(error)
        }
    }
}

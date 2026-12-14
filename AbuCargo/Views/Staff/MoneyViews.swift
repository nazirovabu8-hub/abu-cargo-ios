import SwiftUI

// MARK: - Overdue (admin)

struct OverdueView: View {
    @EnvironmentObject private var store: ClientStore
    @StateObject private var ready = LiveQuery<Package>()
    @State private var question: Question?
    @State private var toast: Toast?

    var body: some View {
        ScrollView {
            LiveContent(query: ready) { all in list(all) }
        }
        .onAppear { ready.listen(Repo.readyQuery) { Package(id: $0, data: $1) } }
        .question($question)
        .toast($toast)
    }

    @ViewBuilder private func list(_ all: [Package]) -> some View {
        let now = Date()
        let late = all.filter { $0.isOverdue(now, holdDays: store.settings.holdDays) }
            .sorted { $0.daysWaiting(now) > $1.daysWaiting(now) }
        if late.isEmpty {
            EmptyStateView(text: tr("overdue_empty"), icon: "hand.thumbsup")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(late) { p in row(p, now) }
            }
            .padding(16)
        }
    }

    private func row(_ p: Package, _ now: Date) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(p.daysWaiting(now))")
                .font(.headline).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Brand.red, in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text("\(p.ownerCode) · \(p.ownerName)").font(.headline)
                Text("\(kgStr(p.kg)) кг · \(money(p.price)) ₸ · \(dateStr(p.readyAt))")
                    .font(.caption).foregroundStyle(.secondary)
                Text(p.tracks.joined(separator: ", ")).font(.system(size: 12, design: .monospaced))
                Button(tr("overdue_sell")) {
                    question = Question(text: tr("overdue_sell_q", ["c": p.ownerCode])) {
                        do {
                            try await Repo.sell(p)
                            toast = .ok(tr("saved"))
                        } catch {
                            toast = .fail(error)
                        }
                    }
                }
                .buttonStyle(.bordered).tint(Brand.red)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .card()
    }
}

// MARK: - Remote payments (admin)

/// Who paid, when, how much and where the goods lie. "На складе" = paid and
/// still waiting; "Выдано" = paid and handed over during the last 30 days.
struct PaidView: View {
    @StateObject private var ready = LiveQuery<Package>()
    @StateObject private var recent = LiveQuery<Package>()
    @State private var tab = 0
    @State private var query = ""

    private func newest(_ list: [Package]) -> [Package] {
        list.sorted { ($0.paidAt ?? .distantPast) > ($1.paidAt ?? .distantPast) }
    }

    private var waiting: [Package] { newest((ready.items ?? []).filter { $0.isPaid }) }
    private var issued: [Package] { newest((recent.items ?? []).filter { $0.status == "issued" }) }

    private var shown: [Package] {
        let q = query.trimmingCharacters(in: .whitespaces).uppercased()
        return (tab == 0 ? waiting : issued).filter {
            q.isEmpty || "\($0.ownerCode) \($0.ownerName) \($0.listNo)".uppercased().contains(q)
        }
    }

    var body: some View {
        let list = shown
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                Picker("", selection: $tab) {
                    Text("\(tr("paid_in_wh")) (\(waiting.count))").tag(0)
                    Text("\(tr("pickup_done")) (\(issued.count))").tag(1)
                }
                .pickerStyle(.segmented)
                SearchField(text: $query)
                if tab == 1 { Text(tr("paid_30d")).font(.caption).foregroundStyle(Brand.textMuted) }
            }
            .padding(12)
            ScrollView {
                LiveContent(query: tab == 0 ? ready : recent) { _ in
                    if list.isEmpty {
                        EmptyStateView(text: tr("paid_empty"), icon: "creditcard")
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { p in
                                row(p)
                                Divider()
                            }
                        }
                        .background(Color.white)
                    }
                }
            }
            Text(tr("list_total", ["n": list.count, "sum": money(list.reduce(0) { $0 + $1.price })]))
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(12)
                .background(Color.white)
        }
        .onAppear {
            ready.listen(Repo.readyQuery) { Package(id: $0, data: $1) }
            recent.listen(Repo.paidSinceQuery(Date().addingTimeInterval(-30 * 86400))) { Package(id: $0, data: $1) }
        }
    }

    private func row(_ p: Package) -> some View {
        HStack(spacing: 8) {
            Text("\(p.listNo)").foregroundStyle(Brand.textMuted).frame(width: 42, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.ownerCode).fontWeight(.semibold)
                Text("\(p.ownerName) · \(dateStr(p.paidAt))").font(.caption).foregroundStyle(Brand.textMuted)
            }
            .lineLimit(1)
            Spacer()
            Text(p.placeText).frame(width: 46, alignment: .leading)
            Text("\(money(p.price)) ₸").fontWeight(.bold).foregroundStyle(Brand.green)
                .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }
}

// MARK: - Daily cash report (admin)

/// Cash, remote payments and who received what on one Kazakhstan day.
struct CashView: View {
    @StateObject private var issued = LiveQuery<Package>()
    @StateObject private var paid = LiveQuery<Package>()
    @State private var day = KzTime.day()
    @State private var names: [String: String] = [:]

    private var isToday: Bool { day >= KzTime.day() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                dayPicker
                if let e = issued.error ?? paid.error {
                    EmptyStateView(text: "\(tr("error")): \(e)", icon: "exclamationmark.triangle")
                } else if let i = issued.items, let p = paid.items {
                    report(CashReport(issued: i, paid: p))
                } else {
                    ProgressView().padding(40).frame(maxWidth: .infinity)
                }
            }
            .padding(12)
        }
        .onAppear { subscribe() }
        .onChange(of: day) { _ in subscribe() }
    }

    private func subscribe() {
        let from = KzTime.start(ofDay: day), to = KzTime.start(ofDay: day + 1)
        issued.listen(Repo.rangeQuery("issuedAt", from: from, to: to), key: "\(day)") { Package(id: $0, data: $1) }
        paid.listen(Repo.rangeQuery("paidAt", from: from, to: to), key: "\(day)") { Package(id: $0, data: $1) }
    }

    private var dayPicker: some View {
        HStack {
            Button { day -= 1 } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
            Spacer()
            Text(isToday ? "\(tr("today")), \(KzTime.dayText(day))" : KzTime.dayText(day)).font(.headline)
            Spacer()
            if !isToday { Button(tr("today")) { day = KzTime.day() } }
            Button { day += 1 } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .disabled(isToday)
        }
    }

    @ViewBuilder private func report(_ r: CashReport) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr("cash_total")).foregroundStyle(Brand.headerSub)
            Text("\(money(r.total)) ₸").font(.system(size: 30, weight: .heavy)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Brand.blue, in: RoundedRectangle(cornerRadius: 14))
        HStack(spacing: 8) {
            tile(tr("cash_cash"), r.cash, "banknote")
            tile(tr("cash_remote"), r.remote, "iphone")
        }
        if r.entries.isEmpty {
            EmptyStateView(text: tr("cash_empty"), icon: "banknote")
        } else {
            staffSums(r.byStaff)
            Text("\(tr("cash_ops")) (\(r.entries.count))").font(.headline).padding(.top, 8)
            ForEach(r.entries) { e in
                entryRow(e)
                Divider()
            }
        }
    }

    private func staffSums(_ sums: [CashReport.StaffSum]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("cash_staff")).font(.headline).padding(.top, 8)
            ForEach(sums) { s in
                HStack {
                    Text(names[s.id] ?? "—").lineLimit(1)
                    Spacer()
                    Text("\(tr("cash_cash")): \(money(s.cash)) · \(tr("cash_remote")): \(money(s.remote)) ₸")
                        .font(.caption).foregroundStyle(Brand.textSoft)
                }
            }
        }
        .task(id: sums.map { $0.id }) { await loadNames(sums.map { $0.id }) }
    }

    @MainActor private func loadNames(_ ids: [String]) async {
        for id in ids where !id.isEmpty && names[id] == nil {
            if let u = try? await Repo.user(id) { names[id] = u.name }
        }
    }

    private func entryRow(_ e: CashEntry) -> some View {
        HStack(spacing: 8) {
            Text(KzTime.timeText(e.at)).font(.caption).foregroundStyle(Brand.textMuted).frame(width: 44, alignment: .leading)
            Image(systemName: e.remote ? "iphone" : "banknote").foregroundStyle(e.remote ? Brand.blue : Brand.green)
                .frame(width: 24)
            Text("№\(e.package.listNo) · \(e.package.ownerCode)").fontWeight(.semibold).lineLimit(1)
            Spacer()
            Text("\(money(e.amount)) ₸").fontWeight(.bold)
        }
        .padding(.vertical, 4)
    }

    private func tile(_ label: String, _ amount: Int, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(label, systemImage: icon).font(.caption).foregroundStyle(Brand.textMuted)
            Text("\(money(amount)) ₸").font(.system(size: 19, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .card()
    }
}

// MARK: - Statistics (admin)

struct StatsView: View {
    @EnvironmentObject private var store: ClientStore
    @State private var data: Stats?
    @State private var errorText: String?

    private struct Stats {
        var china = 0, almaty = 0, accepted = 0, clients = 0
        var closed: [Package] = []
        var paid: [Package] = []
        var ready: [Package] = []
    }

    var body: some View {
        ScrollView {
            if let data {
                content(data)
            } else if let errorText {
                EmptyStateView(text: "\(tr("error")): \(errorText)", icon: "exclamationmark.triangle")
            } else {
                ProgressView().controlSize(.large).padding(40).frame(maxWidth: .infinity)
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func content(_ d: Stats) -> some View {
        let issued = d.closed.filter { $0.status == "issued" }
        let overdue = d.ready.filter { $0.isOverdue(holdDays: store.settings.holdDays) }.count
        return VStack(alignment: .leading, spacing: 12) {
            Text(tr("stats_week")).font(.title3.bold())
            tiles([
                (tr("stats_kg"), kgStr(issued.reduce(0) { $0 + $1.kg })),
                (tr("stats_revenue"), money(CashReport(issued: d.closed, paid: d.paid).total)),
                (tr("stats_issued"), "\(issued.count)"),
            ])
            Text(tr("stats_now")).font(.title3.bold()).padding(.top, 8)
            tiles([
                (tr("stats_china"), "\(d.china)"),
                (tr("stats_almaty"), "\(d.almaty)"),
                (tr("stats_accepted"), "\(d.accepted)"),
                (tr("stats_ready"), "\(d.ready.count)"),
                (tr("stats_overdue"), "\(overdue)"),
                (tr("stats_clients"), "\(d.clients)"),
            ])
        }
        .padding(16)
    }

    private func tiles(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.0).font(.subheadline).foregroundStyle(.secondary)
                    Text(item.1).font(.system(size: 26, weight: .heavy)).foregroundStyle(Brand.blueDark)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .card()
            }
        }
    }

    @MainActor private func load() async {
        do {
            let week = Date().addingTimeInterval(-7 * 86400)
            var d = Stats()
            d.china = try await count(.china)
            d.almaty = try await count(.almaty)
            d.accepted = try await count(.accepted)
            d.clients = try await Repo.count(Repo.users)
            d.closed = try await Repo.loadPackages(
                Repo.rangeQuery("issuedAt", from: week, to: Date().addingTimeInterval(86400)))
            d.paid = try await Repo.loadPackages(Repo.paidSinceQuery(week))
            d.ready = try await Repo.loadPackages(Repo.readyQuery)
            data = d
            errorText = nil
        } catch {
            if !Task.isCancelled && data == nil { errorText = error.localizedDescription }
        }
    }

    private func count(_ s: TrackStatus) async throws -> Int {
        try await Repo.count(Repo.tracks.whereField("status", isEqualTo: s.rawValue))
    }
}

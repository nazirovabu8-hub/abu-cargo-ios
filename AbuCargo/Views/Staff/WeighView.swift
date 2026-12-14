import SwiftUI

/// Weighing: "Ждут" = accepted tracks grouped by client, waiting to be weighed;
/// "Взвешено" = weighed packages waiting for pickup, numbered like the paper
/// list (70, 71 …), sortable, copyable as text for WhatsApp.
struct WeighView: View {
    @EnvironmentObject private var store: ClientStore
    @StateObject private var accepted = LiveQuery<Track>()
    @StateObject private var ready = LiveQuery<Package>()
    @State private var tab = 0
    @State private var toast: Toast?

    /// Tracks of one client.
    private struct ClientTracks: Identifiable {
        let id: String // client uid
        let tracks: [Track]
        var code: String { tracks.first?.ownerCode ?? "" }
    }

    private var groups: [ClientTracks] {
        let owned = (accepted.items ?? []).filter { $0.owner != nil }
        return Dictionary(grouping: owned) { $0.owner ?? "" }
            .map { ClientTracks(id: $0.key, tracks: $0.value.sorted { $0.code < $1.code }) }
            .sorted { $0.code < $1.code }
    }

    private var withoutOwner: Int { (accepted.items ?? []).filter { $0.owner == nil }.count }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("\(tr("w_pending")) (\(groups.count))").tag(0)
                Text("\(tr("w_done")) (\(ready.items?.count ?? 0))").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(12)
            // both lists stay alive, so typed weights are not lost when switching
            ZStack {
                pending.opacity(tab == 0 ? 1 : 0).allowsHitTesting(tab == 0).accessibilityHidden(tab != 0)
                if tab == 1 { WeighedList(ready: ready, toast: $toast) }
            }
            .frame(maxHeight: .infinity)
        }
        .onAppear {
            accepted.listen(Repo.acceptedQuery) { Track(code: $0, data: $1) }
            ready.listen(Repo.readyQuery) { Package(id: $0, data: $1) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(tr("ok")) { hideKeyboard() }
            }
        }
        .toast($toast)
    }

    private var pending: some View {
        ScrollView {
            LiveContent(query: accepted) { all in
                if all.isEmpty {
                    EmptyStateView(text: tr("weigh_empty"), icon: "scalemass")
                } else {
                    VStack(spacing: 10) {
                        if withoutOwner > 0 {
                            Label("\(tr("s_unclaimed")): \(withoutOwner)", systemImage: "questionmark.circle")
                                .foregroundStyle(Brand.orangeText)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(Brand.orangeBg, in: RoundedRectangle(cornerRadius: 10))
                        }
                        ForEach(groups) { g in
                            WeighCard(tracks: g.tracks, rate: store.settings.pricePerKg, toast: $toast)
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 24)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// One client whose goods wait for the scales.
private struct WeighCard: View {
    let tracks: [Track]
    let rate: Int
    @Binding var toast: Toast?
    @State private var kg = ""
    @State private var place = ""
    @State private var price = ""
    @State private var priceEdited = false
    @State private var busy = false

    private var pieces: Int { tracks.reduce(0) { $0 + $1.pieces } }
    private var kgValue: Double { parseDecimal(kg) ?? 0 }
    private var priceValue: Int { Int(digitsOnly(price)) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(tracks.first?.ownerCode ?? "").font(.system(size: 17, weight: .heavy)).foregroundStyle(Brand.blueDark)
                Text(tracks.first?.ownerName ?? "").foregroundStyle(Brand.textMuted).lineLimit(1)
                Spacer()
                Text("\(tr("tracks_n", ["n": tracks.count])) · \(tr("pcs", ["n": pieces]))")
                    .font(.caption).foregroundStyle(Brand.textMuted)
            }
            Text(tracks.map { $0.pieces > 1 ? "\($0.code) ×\($0.pieces)" : $0.code }.joined(separator: "  "))
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(Brand.textSoft)
            HStack(alignment: .bottom, spacing: 6) {
                LabeledField(label: tr("weigh_kg"), text: $kg, keyboard: .decimalPad)
                LabeledField(label: tr("w_place"), text: $place, hint: "\(pieces)")
                LabeledField(label: tr("weigh_price"), text: editedPrice, keyboard: .numberPad)
                Button { done() } label: {
                    Group {
                        if busy { ProgressView().tint(.white) } else { Image(systemName: "checkmark").font(.headline) }
                    }
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(canSave ? Brand.green : Brand.line, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .disabled(!canSave)
                .accessibilityLabel(tr("weigh_done"))
            }
        }
        .padding(12)
        .card()
        .onChange(of: kg) { _ in
            guard !priceEdited else { return }
            price = kgValue == 0 ? "" : String(Int((kgValue * Double(rate)).rounded()))
        }
    }

    private var canSave: Bool { kgValue > 0 && priceValue > 0 && !busy }

    /// A price typed by hand is no longer recalculated from the weight.
    private var editedPrice: Binding<String> {
        Binding(get: { price }, set: { v in
            if v != price {
                price = v
                priceEdited = true
            }
        })
    }

    private func done() {
        guard canSave else { return }
        busy = true
        hideKeyboard()
        let code = tracks.first?.ownerCode ?? ""
        Task { @MainActor in
            do {
                let no = try await Repo.makePackage(tracks, kg: kgValue, price: priceValue,
                                                    place: place.trimmingCharacters(in: .whitespaces))
                // the card disappears by itself when its tracks become "ready"
                toast = .ok(tr("w_ready_no", ["n": no, "c": code]))
            } catch {
                busy = false
                toast = .fail(error)
            }
        }
    }
}

/// One line of the copied list, in the paper format: "70.FERUZA2007.....3.....602ТГ".
func listLine(_ p: Package) -> String {
    "\(p.listNo).\(p.ownerCode).....\(p.placeText).....\(p.isPaid ? tr("paid").uppercased() : "\(p.price)ТГ")"
}

private struct WeighedList: View {
    @ObservedObject var ready: LiveQuery<Package>
    @Binding var toast: Toast?
    @State private var byNumber = false
    @State private var editing: Package?
    @State private var askNumber = false
    @State private var number = ""

    private var list: [Package] {
        (ready.items ?? []).sorted { a, b in
            if byNumber || a.ownerCode == b.ownerCode { return a.listNo < b.listNo }
            return a.ownerCode < b.ownerCode
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $byNumber) {
                    Text(tr("sort_az")).tag(false)
                    Text(tr("sort_no")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 130)
                Spacer()
                Button {
                    UIPasteboard.general.string = list.map { listLine($0) }.joined(separator: "\n")
                    toast = .ok("\(tr("copied")): \(list.count)")
                } label: {
                    Label(tr("copy_list"), systemImage: "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .disabled(list.isEmpty)
                Menu {
                    Button(tr("list_reset")) { askNextNumber() }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 40, height: 40)
                }
            }
            .padding(.horizontal, 12)
            ScrollView {
                LiveContent(query: ready) { _ in
                    if list.isEmpty {
                        EmptyStateView(text: tr("pickup_none"), icon: "shippingbox")
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { p in
                                Button { editing = p } label: { row(p) }.buttonStyle(.plain)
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
        .sheet(item: $editing) { p in PackageEditor(package: p, toast: $toast) }
        .alert(tr("list_reset"), isPresented: $askNumber) {
            TextField("", text: $number).keyboardType(.numberPad)
            Button(tr("cancel"), role: .cancel) {}
            Button(tr("save")) { saveNextNumber() }
        } message: {
            Text(tr("list_next_no"))
        }
    }

    private func row(_ p: Package) -> some View {
        HStack(spacing: 8) {
            Text("\(p.listNo)").foregroundStyle(Brand.textMuted).frame(width: 44, alignment: .leading)
            Text(p.ownerCode).fontWeight(.semibold).lineLimit(1)
            Spacer()
            Text(p.placeText).frame(width: 52, alignment: .leading)
            if p.isPaid {
                Text(tr("paid")).font(.caption.bold()).foregroundStyle(Brand.green).frame(width: 84, alignment: .trailing)
            } else {
                Text("\(money(p.price)) ₸").frame(width: 84, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    private func askNextNumber() {
        Task { @MainActor in
            do {
                let next = try await Repo.nextListNo()
                number = "\(next)"
                askNumber = true
            } catch {
                toast = .fail(error)
            }
        }
    }

    private func saveNextNumber() {
        guard let n = Int(digitsOnly(number)), n >= 1 else { return }
        Task { @MainActor in
            do {
                try await Repo.resetListNo(n)
                toast = .ok(tr("saved"))
            } catch {
                toast = .fail(error)
            }
        }
    }
}

/// Corrects weight, place and price of a weighed package.
private struct PackageEditor: View {
    let package: Package
    @Binding var toast: Toast?
    @Environment(\.dismiss) private var dismiss
    @State private var kg: String
    @State private var place: String
    @State private var price: String
    @State private var busy = false
    @State private var errorText: String?

    init(package: Package, toast: Binding<Toast?>) {
        self.package = package
        _toast = toast
        _kg = State(initialValue: kgStr(package.kg))
        _place = State(initialValue: package.place)
        _price = State(initialValue: "\(package.price)")
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledField(label: tr("weigh_kg"), text: $kg, keyboard: .decimalPad)
                LabeledField(label: tr("w_place"), text: $place)
                LabeledField(label: tr("weigh_price"), text: $price, keyboard: .numberPad)
                if let errorText { Text(errorText).foregroundStyle(Brand.red) }
            }
            .navigationTitle("№\(package.listNo) · \(package.ownerCode)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("save")) { save() }.disabled(busy || newKg == nil || newPrice == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The field shows one decimal; an untouched weight keeps its exact value.
    private var newKg: Double? {
        if kg == kgStr(package.kg) { return package.kg }
        guard let v = parseDecimal(kg), v > 0 else { return nil }
        return v
    }

    private var newPrice: Int? {
        guard let v = Int(digitsOnly(price)), v > 0 else { return nil }
        return v
    }

    private func save() {
        guard let k = newKg, let p = newPrice else { return }
        busy = true
        Task { @MainActor in
            do {
                try await Repo.updatePackage(package.id, kg: k, place: place, price: p)
                toast = .ok(tr("saved"))
                dismiss()
            } catch {
                busy = false
                errorText = error.localizedDescription
            }
        }
    }
}

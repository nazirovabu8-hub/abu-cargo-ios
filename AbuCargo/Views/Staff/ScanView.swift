import SwiftUI

// MARK: - Acceptance

/// Warehouse acceptance with the camera, a Bluetooth scanner (it types the
/// code and presses Enter) or by hand.
struct ScanView: View {
    @State private var text = ""
    @State private var history: [ScanResult] = []
    @State private var undone: Set<UUID> = []
    @State private var busy = false
    @State private var camera = false
    @State private var toast: Toast?
    @FocusState private var focused: Bool

    private struct Look {
        let color: Color
        let icon: String
        let text: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button { camera = true } label: { Label(tr("cam_scan"), systemImage: "camera.fill") }
                    .buttonStyle(BigButtonStyle())
                HStack {
                    Image(systemName: "barcode.viewfinder").foregroundStyle(.secondary)
                    TextField(tr("scan_hint"), text: $text)
                        .font(.system(size: 18, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .submitLabel(.done)
                        .focused($focused)
                        .onSubmit { submit() }
                    if busy { ProgressView() }
                }
                .fieldBox()
                if let last = history.first { bigResult(last) }
                Text(tr("scan_session", ["n": history.filter { canUndo($0) }.count])).font(.headline)
                ForEach(Array(history.dropFirst())) { r in row(r) }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .toast($toast)
        .fullScreenCover(isPresented: $camera) {
            CameraScannerView(title: tr("s_scan")) { code in await cameraScan(code) }
        }
    }

    private func submit() {
        let code = text
        text = ""
        focused = true // ready for the next code of a Bluetooth scanner
        guard !code.trimmingCharacters(in: .whitespaces).isEmpty, !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let r = try await Repo.scan(code)
                history.insert(r, at: 0)
            } catch {
                toast = .fail(error)
            }
        }
    }

    @MainActor private func cameraScan(_ code: String) async -> ScanFeedback? {
        do {
            let r = try await Repo.scan(code)
            history.insert(r, at: 0)
            let l = look(r)
            var lines = [l.text]
            if let t = r.track, t.owner != nil { lines.append("\(t.ownerCode) · \(t.ownerName)") }
            lines.append(r.code)
            return ScanFeedback(text: lines.joined(separator: "\n"), color: l.color)
        } catch {
            return ScanFeedback(text: "\(tr("error")): \(error.localizedDescription)", color: Brand.red)
        }
    }

    private func canUndo(_ r: ScanResult) -> Bool {
        (r.kind == .accepted || r.kind == .acceptedNoBatch) && !undone.contains(r.id)
    }

    private func undo(_ r: ScanResult) {
        Task { @MainActor in
            do {
                try await Repo.undoScan(r.code)
                undone.insert(r.id)
                toast = Toast(text: tr("scan_undone"))
            } catch {
                toast = .fail(error)
            }
        }
    }

    private func look(_ r: ScanResult) -> Look {
        let noOwner = r.track?.owner == nil
        let suffix = noOwner ? " · " + tr("scan_no_owner") : ""
        switch r.kind {
        case .accepted:
            return Look(color: noOwner ? Brand.orange : Brand.green,
                        icon: noOwner ? "questionmark.circle" : "checkmark.circle.fill",
                        text: tr("scan_ok") + suffix)
        case .acceptedNoBatch:
            return Look(color: Brand.orangeText, icon: "exclamationmark.circle", text: tr("scan_unknown") + suffix)
        case .duplicate:
            return Look(color: Brand.orange, icon: "repeat", text: tr("scan_dup"))
        case .late:
            return Look(color: Brand.textMuted, icon: "info.circle",
                        text: tr("scan_status_late", ["s": statusText(r.track?.status ?? .accepted)]))
        case .invalid:
            return Look(color: Brand.red, icon: "xmark.octagon", text: tr("track_invalid"))
        }
    }

    private func bigResult(_ r: ScanResult) -> some View {
        let l = look(r)
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: l.icon).font(.system(size: 40))
            VStack(alignment: .leading, spacing: 4) {
                Text(l.text).font(.title3.bold())
                Text(r.code).font(.system(.body, design: .monospaced))
                if let t = r.track {
                    if t.owner != nil { Text("\(t.ownerCode) · \(t.ownerName)").font(.title2.weight(.black)) }
                    if t.pieces > 1 { Text(tr("pieces", ["n": t.pieces])).font(.headline) }
                }
                if canUndo(r) {
                    Button(tr("scan_undo")) { undo(r) }.buttonStyle(.bordered).tint(.white).padding(.top, 4)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(l.color, in: RoundedRectangle(cornerRadius: 16))
    }

    private func row(_ r: ScanResult) -> some View {
        let l = look(r)
        let isUndone = undone.contains(r.id)
        return HStack(spacing: 10) {
            Image(systemName: isUndone ? "arrow.uturn.backward" : l.icon)
                .foregroundStyle(isUndone ? Color.gray : l.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.code).font(.system(.subheadline, design: .monospaced)).strikethrough(isUndone)
                Text(l.text).font(.caption).foregroundStyle(.secondary)
                if let t = r.track, t.owner != nil {
                    Text("\(t.ownerCode) \(t.ownerName)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if canUndo(r) { Button(tr("scan_undo")) { undo(r) }.font(.subheadline) }
        }
        .padding(12)
        .card()
    }
}

// MARK: - Accepted goods without an owner

struct UnclaimedView: View {
    @StateObject private var accepted = LiveQuery<Track>()
    @State private var assigning: Track?
    @State private var clientCode = ""
    @State private var question: Question?
    @State private var toast: Toast?

    var body: some View {
        ScrollView {
            LiveContent(query: accepted) { all in list(all) }
        }
        .onAppear { accepted.listen(Repo.acceptedQuery) { Track(code: $0, data: $1) } }
        .alert(tr("client_code"),
               isPresented: Binding(get: { assigning != nil }, set: { if !$0 { assigning = nil } }),
               presenting: assigning) { t in
            TextField("ABU4433", text: $clientCode)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
            Button(tr("cancel"), role: .cancel) {}
            Button(tr("ok")) { assign(t) }
        } message: { t in
            Text(t.code)
        }
        .question($question)
        .toast($toast)
    }

    @ViewBuilder private func list(_ all: [Track]) -> some View {
        let free = all.filter { $0.owner == nil }
            .sorted { ($0.acceptedAt ?? .distantPast) > ($1.acceptedAt ?? .distantPast) }
        if free.isEmpty {
            EmptyStateView(text: tr("unclaimed_empty"), icon: "checkmark.seal")
        } else {
            LazyVStack(spacing: 10) {
                ForEach(free) { t in row(t) }
            }
            .padding(16)
        }
    }

    private func info(_ t: Track) -> String {
        var out: [String] = []
        if let b = t.batch { out.append(b) }
        if t.notInBatch { out.append(tr("scan_unknown")) }
        if t.pieces > 1 { out.append(tr("pieces", ["n": t.pieces])) }
        out.append(dateStr(t.acceptedAt))
        return out.joined(separator: " · ")
    }

    private func row(_ t: Track) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t.code).font(.system(.body, design: .monospaced).weight(.semibold)).textSelection(.enabled)
            Text(info(t)).font(.caption).foregroundStyle(.secondary)
            HStack {
                Button {
                    clientCode = ""
                    assigning = t
                } label: {
                    Label(tr("unclaimed_assign"), systemImage: "person.badge.plus")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button {
                    question = Question(text: "\(tr("scan_undo")): \(t.code)?") {
                        do { try await Repo.undoScan(t.code) } catch { toast = .fail(error) }
                    }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(tr("scan_undo"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card()
    }

    private func assign(_ t: Track) {
        let code = clientCode
        Task { @MainActor in
            do {
                guard let c = try await Repo.findClient(code: code) else {
                    toast = .bad(tr("client_not_found"))
                    return
                }
                try await Repo.assignOwner(t.code, to: c)
                toast = .ok("\(tr("saved")): \(c.code)")
            } catch {
                toast = .fail(error)
            }
        }
    }
}

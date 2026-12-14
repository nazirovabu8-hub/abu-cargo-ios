import SwiftUI
import UniformTypeIdentifiers

// MARK: - Upload a batch (admin)

struct UploadView: View {
    @State private var batch: ParsedBatch?
    @State private var code = ""
    @State private var kg = ""
    @State private var status = TrackStatus.china
    @State private var picking = false
    @State private var busy = false
    @State private var done = 0
    @State private var toast: Toast?

    private static let fileTypes: [UTType] =
        [.plainText, .commaSeparatedText] + [UTType(filenameExtension: "xlsx")].compactMap { $0 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button { picking = true } label: { Label(tr("upload_pick"), systemImage: "doc.badge.plus") }
                    .buttonStyle(BigButtonStyle(outlined: true))
                    .disabled(busy)
                if let batch { form(batch) }
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .fileImporter(isPresented: $picking, allowedContentTypes: Self.fileTypes) { result in
            do { try open(try result.get()) } catch { toast = .fail(error) }
        }
        .toast($toast)
    }

    private func form(_ b: ParsedBatch) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("upload_summary", ["u": b.uniqueCount, "t": b.totalLines, "r": b.repeatedCount])).font(.headline)
            if !b.invalid.isEmpty {
                Text(tr("upload_invalid", ["n": b.invalid.count])).foregroundStyle(Brand.red)
                Text(b.invalid.prefix(20).joined(separator: ", ")).font(.system(size: 13, design: .monospaced))
            }
            LabeledField(label: tr("upload_code"), text: $code)
            Text(tr("upload_status")).font(.subheadline)
            Picker("", selection: $status) {
                Text(statusText(.china)).tag(TrackStatus.china)
                Text(statusText(.almaty)).tag(TrackStatus.almaty)
            }
            .pickerStyle(.segmented)
            LabeledField(label: tr("upload_china_kg"), text: $kg, keyboard: .decimalPad)
            if busy {
                ProgressView(value: Double(min(done, b.uniqueCount)), total: Double(max(b.uniqueCount, 1)))
                Text(tr("upload_progress", ["n": done, "t": b.uniqueCount])).font(.footnote)
            }
            Button { upload(b) } label: { Label(tr("upload_go"), systemImage: "icloud.and.arrow.up") }
                .buttonStyle(BigButtonStyle())
                .disabled(busy || b.uniqueCount == 0 || cleanCode.isEmpty)
        }
        .disabled(busy)
        .padding(16)
        .card()
    }

    /// "/" would be a path separator in Firestore.
    private var cleanCode: String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: "/", with: "-")
    }

    private func open(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent
        let b = ParsedBatch(lines: try BatchFile.lines(Data(contentsOf: url), fileName: name), fileName: name)
        batch = b
        code = b.code
    }

    private func upload(_ b: ParsedBatch) {
        hideKeyboard()
        var p = b
        p.code = cleanCode
        busy = true
        done = 0
        Task { @MainActor in
            defer { busy = false }
            do {
                let n = try await Repo.upload(p, status: status, chinaKg: parseDecimal(kg) ?? 0) { n in done = n }
                toast = .ok(tr("upload_done", ["n": n]))
                batch = nil
                kg = ""
            } catch {
                toast = .fail(error)
            }
        }
    }
}

// MARK: - Batches (admin)

struct BatchesView: View {
    @StateObject private var batches = LiveQuery<Batch>()
    @State private var question: Question?
    @State private var toast: Toast?

    var body: some View {
        ScrollView {
            LiveContent(query: batches) { list in
                if list.isEmpty {
                    EmptyStateView(text: tr("not_found"))
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(list) { b in row(b) }
                    }
                    .padding(16)
                }
            }
        }
        .onAppear {
            batches.listen(Repo.batches.order(by: "createdAt", descending: true).limit(to: 100)) {
                Batch(id: $0, data: $1)
            }
        }
        .question($question)
        .toast($toast)
    }

    private func row(_ b: Batch) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink { BatchDetailsView(batch: b) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(b.code).font(.headline)
                        Text(tr("batch_tracks", ["n": b.count, "p": b.pieces, "kg": kgStr(b.chinaKg)])).font(.subheadline)
                        Text(dateStr(b.createdAt)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusChip(b.status)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if b.status == .china {
                Button(tr("batch_almaty")) {
                    question = Question(text: tr("batch_almaty_q", ["c": b.code])) { await markAlmaty(b) }
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .card()
    }

    @MainActor private func markAlmaty(_ b: Batch) async {
        do {
            let n = try await Repo.markBatchAlmaty(b)
            toast = .ok(tr("upload_done", ["n": n]))
        } catch {
            toast = .fail(error)
        }
    }
}

struct BatchDetailsView: View {
    let batch: Batch
    @State private var tracks: [Track]?
    @State private var errorText: String?

    var body: some View {
        ScrollView {
            if let tracks {
                LazyVStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(TrackStatus.allCases, id: \.self) { s in
                            let n = tracks.filter { $0.status == s }.count
                            if n > 0 { Text("\(statusText(s)): \(n)") }
                        }
                        Text("\(tr("s_unclaimed")): \(tracks.filter { $0.owner == nil }.count)")
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(.bottom, 6)
                    ForEach(tracks) { t in TrackRow(track: t, detail: ownerText(t)) }
                }
                .padding(16)
            } else if let errorText {
                EmptyStateView(text: "\(tr("error")): \(errorText)", icon: "exclamationmark.triangle")
            } else {
                ProgressView().padding(40).frame(maxWidth: .infinity)
            }
        }
        .background(Brand.bg)
        .staffBar(batch.code)
        .task {
            do { tracks = try await Repo.tracksOfBatch(batch.code) } catch { errorText = error.localizedDescription }
        }
    }
}

func ownerText(_ t: Track) -> String { t.owner == nil ? "—" : "\(t.ownerCode) · \(t.ownerName)" }

/// Track code with one line of details and its status.
struct TrackRow: View {
    let track: Track
    let detail: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.code).font(.system(.subheadline, design: .monospaced)).textSelection(.enabled)
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            StatusChip(track.status)
        }
        .padding(12)
        .card()
    }
}

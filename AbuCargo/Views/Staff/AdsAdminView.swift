import AVFoundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Colors the admin can pick for an ad (same as on Android).
private let adColors: [UInt32] = [
    0xFF1F6E9E, 0xFF0F3F63, 0xFF1E7B45, 0xFFC2570C, 0xFFC62828, 0xFF6A1B9A, 0xFF00838F, 0xFF37474F,
]

/// Size limits for ad files (storage.rules check the same).
private let imageMaxMb = 3
private let videoMaxMb = 20

// MARK: - Ads (admin)

struct AdsAdminView: View {
    @StateObject private var ads = LiveQuery<Ad>()
    @State private var editing: Editing?
    @State private var question: Question?
    @State private var toast: Toast?

    private struct Editing: Identifiable {
        let id = UUID()
        let ad: Ad? // nil = a new ad
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button { editing = Editing(ad: nil) } label: { Label(tr("ad_new"), systemImage: "plus") }
                    .buttonStyle(BigButtonStyle())
                Text(tr("ad_hint")).font(.footnote).foregroundStyle(.secondary)
                LiveContent(query: ads) { list in
                    if list.isEmpty {
                        EmptyStateView(text: tr("ad_empty"), icon: "megaphone")
                    } else {
                        LazyVStack(spacing: 18) {
                            ForEach(newestFirst(list)) { ad in row(ad) }
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear { ads.listen(Repo.ads) { Ad(id: $0, data: $1) } }
        .sheet(item: $editing) { e in AdEditor(ad: e.ad) { toast = .ok(tr("saved")) } }
        .question($question)
        .toast($toast)
    }

    private func newestFirst(_ list: [Ad]) -> [Ad] {
        list.sorted { ($0.createdAt ?? .distantFuture) > ($1.createdAt ?? .distantFuture) }
    }

    private func row(_ ad: Ad) -> some View {
        VStack(spacing: 4) {
            AdCard(ad: ad).frame(height: ad.hasMedia ? 190 : 132).opacity(ad.active ? 1 : 0.45)
            HStack(spacing: 18) {
                Toggle(tr("ad_active"), isOn: Binding(get: { ad.active }, set: { setActive(ad, $0) }))
                    .font(.subheadline)
                Button { editing = Editing(ad: ad) } label: { Image(systemName: "pencil") }
                    .accessibilityLabel(tr("ad_edit"))
                Button {
                    question = Question(text: tr("ad_del_q")) {
                        do { try await Repo.deleteAd(ad) } catch { toast = .fail(error) }
                    }
                } label: {
                    Image(systemName: "trash").foregroundStyle(Brand.red)
                }
                .accessibilityLabel(tr("ad_del_q"))
            }
            .padding(.horizontal, 4)
        }
    }

    private func setActive(_ ad: Ad, _ on: Bool) {
        Task { @MainActor in
            do { try await Repo.setAdActive(ad, on) } catch { toast = .fail(error) }
        }
    }
}

// MARK: - Editor

private struct AdEditor: View {
    let ad: Ad?
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var text: String
    @State private var link: String
    @State private var button: String
    @State private var color: UInt32
    @State private var upload: AdUpload?
    @State private var preview: UIImage?
    @State private var removed = false
    @State private var photo: PhotosPickerItem?
    @State private var video: PhotosPickerItem?
    @State private var busy = false
    @State private var errorText: String?

    init(ad: Ad?, onSaved: @escaping () -> Void) {
        self.ad = ad
        self.onSaved = onSaved
        _title = State(initialValue: ad?.title ?? "")
        _text = State(initialValue: ad?.text ?? "")
        _link = State(initialValue: ad?.link ?? "")
        _button = State(initialValue: ad?.button ?? "")
        _color = State(initialValue: ad?.color ?? adColors[0])
    }

    private var keepsOldMedia: Bool { upload == nil && !removed && ad?.hasMedia == true }
    private var hasMedia: Bool { upload != nil || keepsOldMedia }

    private var fields: [String: Any] {
        func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return ["title": clean(title), "text": clean(text), "color": Int(color), "link": clean(link), "button": clean(button)]
    }

    /// The ad as the client will see it.
    private var draft: Ad {
        var m = fields
        if keepsOldMedia, let ad {
            m["media"] = ad.media
            m["mediaType"] = ad.mediaType
        }
        return Ad(id: ad?.id ?? "new", data: m)
    }

    private var canSave: Bool {
        !busy && (hasMedia || !draft.title.isEmpty || !draft.text.isEmpty)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    AdCard(ad: draft, preview: preview)
                        .frame(height: hasMedia ? 190 : 132)
                        .allowsHitTesting(false)
                    mediaButtons
                    Text(tr("ad_media_hint", ["img": imageMaxMb, "vid": videoMaxMb]))
                        .font(.caption).foregroundStyle(.secondary)
                    LabeledField(label: tr("ad_title"), text: limited($title, 40))
                    LabeledField(label: tr("ad_text"), text: limited($text, 140))
                    LabeledField(label: tr("ad_link"), text: $link, hint: "https://…  /  +7 777 123 45 67")
                        .textInputAutocapitalization(.never)
                    LabeledField(label: tr("ad_button"), text: limited($button, 20))
                    Text(tr("ad_color")).font(.subheadline)
                    colorPicker
                }
                .padding(16)
                .disabled(busy)
            }
            .background(Brand.bg)
            .safeAreaInset(edge: .bottom) {
                if busy || errorText != nil {
                    HStack {
                        if busy { ProgressView() }
                        if let errorText { Text(errorText).foregroundStyle(Brand.red) }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.white)
                }
            }
            .navigationTitle(ad == nil ? tr("ad_new") : tr("ad_edit"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("cancel")) { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button(tr("save")) { save() }.disabled(!canSave) }
            }
        }
        .interactiveDismissDisabled(busy)
        .onChange(of: photo) { item in
            if let item { Task { await pickImage(item) } }
        }
        .onChange(of: video) { item in
            if let item { Task { await pickVideo(item) } }
        }
    }

    private var mediaButtons: some View {
        HStack {
            PhotosPicker(selection: $photo, matching: .images) { Label(tr("ad_image"), systemImage: "photo") }
                .buttonStyle(.bordered)
            PhotosPicker(selection: $video, matching: .videos) { Label(tr("ad_video"), systemImage: "video") }
                .buttonStyle(.bordered)
            if hasMedia {
                Button(role: .destructive) {
                    upload = nil
                    preview = nil
                    removed = ad?.hasMedia == true
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .accessibilityLabel(tr("ad_media_remove"))
            }
        }
    }

    private var colorPicker: some View {
        HStack(spacing: 8) {
            ForEach(adColors, id: \.self) { c in
                Button { color = c } label: {
                    Circle().fill(Color(hex: c & 0xFFFFFF)).frame(width: 34, height: 34)
                        .overlay { if c == color { Image(systemName: "checkmark").foregroundStyle(.white) } }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func limited(_ b: Binding<String>, _ max: Int) -> Binding<String> {
        Binding(get: { b.wrappedValue }, set: { b.wrappedValue = String($0.prefix(max)) })
    }

    @MainActor private func pickImage(_ item: PhotosPickerItem) async {
        busy = true
        errorText = nil
        defer {
            busy = false
            photo = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                  let jpeg = AdMedia.jpeg(image) else { throw CocoaError(.fileReadCorruptFile) }
            guard jpeg.count <= imageMaxMb * 1024 * 1024 else {
                errorText = tr("ad_too_big", ["mb": imageMaxMb])
                return
            }
            upload = AdUpload(data: jpeg, isVideo: false)
            preview = UIImage(data: jpeg)
            removed = false
        } catch {
            errorText = error.localizedDescription
        }
    }

    @MainActor private func pickVideo(_ item: PhotosPickerItem) async {
        busy = true
        errorText = nil
        defer {
            busy = false
            video = nil
        }
        do {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            let mp4 = try await AdMedia.mp4(movie.url)
            defer { try? FileManager.default.removeItem(at: mp4) }
            let data = try Data(contentsOf: mp4)
            guard data.count <= videoMaxMb * 1024 * 1024 else {
                errorText = tr("ad_too_big", ["mb": videoMaxMb])
                return
            }
            let frame = await AdMedia.firstFrame(mp4)
            upload = AdUpload(data: data, isVideo: true)
            preview = frame ?? UIImage()
            removed = false
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() {
        busy = true
        errorText = nil
        Task { @MainActor in
            do {
                try await Repo.saveAd(ad, fields: fields, upload: upload, removeMedia: removed)
                onSaved()
                dismiss()
            } catch {
                busy = false
                errorText = "\(tr("error")): \(error.localizedDescription)"
            }
        }
    }
}

// MARK: - Files

/// A video copied out of the photo library.
private struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

private enum AdMedia {
    /// iPhone photos are big HEIC files: makes a JPEG of at most 1600 px.
    static func jpeg(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let k = min(1, 1600 / longest)
        let size = CGSize(width: (image.size.width * k).rounded(), height: (image.size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format)
            .jpegData(withCompressionQuality: 0.82) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// iPhone videos are .mov (HEVC): makes an H.264 .mp4 that Android plays too.
    static func mp4(_ source: URL) async throws -> URL {
        guard let export = AVAssetExportSession(asset: AVURLAsset(url: source),
                                                presetName: AVAssetExportPreset1280x720) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        export.outputURL = out
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        await export.export()
        guard export.status == .completed else { throw export.error ?? CocoaError(.fileWriteUnknown) }
        return out
    }

    static func firstFrame(_ url: URL) async -> UIImage? {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        guard let frame = try? await g.image(at: .zero).image else { return nil }
        return UIImage(cgImage: frame)
    }
}

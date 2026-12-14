import AVFoundation
import SwiftUI

/// The ad panel on the client's main screen (same behaviour as Android):
///  - each time the client comes in (app start, back from another app, back to
///    this tab) the next ad in turn is shown;
///  - ads change by themselves: text/picture after 6 s, a video when it ends;
///  - the client can swipe between them.
struct AdPanel: View {
    let ads: [Ad]
    @Environment(\.scenePhase) private var phase
    @State private var index = 0
    @State private var turn = 0
    @State private var touching = false

    private static let interval: UInt64 = 6_000_000_000
    private static let videoFallback: UInt64 = 60_000_000_000 // if a video never reports its end

    private var height: CGFloat { ads.contains { $0.hasMedia } ? 190 : 132 }

    var body: some View {
        if !ads.isEmpty {
            TabView(selection: $index) {
                ForEach(0..<ads.count, id: \.self) { i in
                    AdCard(ad: ads[i], index: i, total: ads.count, playing: i == index,
                           onVideoEnd: videoEndAction(i))
                        .padding(.horizontal, 2)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: height)
            .padding(.top, 14)
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .onChanged { _ in touching = true }
                .onEnded { _ in touching = false })
            // timer: restarts whenever the shown ad changes or the finger is lifted
            .task(id: "\(index)-\(touching)-\(ads.count)") {
                guard ads.count > 1, !touching, index < ads.count else { return }
                try? await Task.sleep(nanoseconds: ads[index].isVideo ? Self.videoFallback : Self.interval)
                if !Task.isCancelled { next() }
            }
            // runs on every appearance (start, tab return) and when the app comes back
            .task(id: phase) { if phase == .active { nextTurn() } }
            .task(id: ads.map(\.id)) { index = ads.isEmpty ? 0 : turn % ads.count }
        }
    }

    /// A video plays once, then the next ad comes; a single ad loops.
    private func videoEndAction(_ i: Int) -> (() -> Void)? {
        guard ads.count > 1 else { return nil }
        return { if i == index { next() } }
    }

    private func next() {
        guard ads.count > 1 else { return }
        withAnimation(.easeInOut(duration: 0.45)) { index = (index + 1) % ads.count }
    }

    /// Counts the client's visits; the ad shown first is the next one in turn.
    private func nextTurn() {
        let t = UserDefaults.standard.integer(forKey: "ad_turn") + 1
        UserDefaults.standard.set(t, forKey: "ad_turn")
        turn = t
        if !ads.isEmpty { index = t % ads.count }
    }
}

struct AdCard: View {
    let ad: Ad
    var index = 0
    var total = 1
    var playing = true
    var onVideoEnd: (() -> Void)?
    /// A picked picture that is not uploaded yet (ad editor).
    var preview: UIImage?

    private var hasMedia: Bool { preview != nil || ad.hasMedia }
    private var color: Color { Color(hex: ad.color & 0xFFFFFF) }
    private var hasText: Bool { !ad.title.isEmpty || !ad.text.isEmpty || ad.hasLink }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if hasMedia {
                color
                if let preview {
                    GeometryReader { g in
                        Image(uiImage: preview).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height).clipped()
                    }
                } else if ad.isVideo {
                    AdVideo(url: ad.media, playing: playing, onEnd: onVideoEnd)
                } else {
                    AdImage(url: ad.media)
                }
                if hasText {
                    LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: .black.opacity(0.7), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .allowsHitTesting(false)
                }
            } else {
                LinearGradient(colors: [color, color.blended(with: .black, by: 0.35)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "megaphone.fill")
                    .font(.system(size: 96))
                    .foregroundStyle(.white.opacity(0.10))
                    .offset(x: 18, y: 22)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            VStack(alignment: .leading, spacing: 4) {
                if hasMedia { Spacer(minLength: 0) }
                if !ad.title.isEmpty {
                    Text(ad.title)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .shadow(color: .black.opacity(0.4), radius: 2)
                }
                if !ad.text.isEmpty {
                    Text(ad.text)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.92))
                        .lineLimit(hasMedia || ad.hasLink ? 2 : 3)
                }
                if !hasMedia { Spacer(minLength: 0) } else { Spacer().frame(height: 4) }
                HStack(spacing: 4) {
                    if ad.hasLink {
                        Text(ad.button.isEmpty ? tr("ad_more") : ad.button)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(color)
                            .lineLimit(1)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(.white, in: Capsule())
                    }
                    Spacer()
                    if total > 1 && total <= 10 {
                        ForEach(0..<total, id: \.self) { n in
                            Capsule()
                                .fill(.white.opacity(n == index ? 0.95 : 0.45))
                                .frame(width: n == index ? 14 : 6, height: 6)
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { if ad.hasLink { openAdLink(ad.link) } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(ad.hasLink ? .isButton : [])
    }
}

private extension Color {
    /// Simple colour blend for iOS 16 (Color.mix needs iOS 18).
    func blended(with other: Color, by f: Double) -> Color {
        let a = UIColor(self), b = UIColor(other)
        var (r1, g1, b1, a1): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        var (r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return Color(.sRGB, red: r1 + (r2 - r1) * f, green: g1 + (g2 - g1) * f, blue: b1 + (b2 - b1) * f, opacity: 1)
    }
}

/// Ad picture from the phone's copy (downloaded once).
struct AdImage: View {
    let url: String
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { g in
            if let image {
                Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) {
            guard let file = try? await MediaCache.shared.file(for: url) else { return }
            image = UIImage(contentsOfFile: file.path)
        }
    }
}

/// Muted video that plays while its ad is on screen; a button turns the sound on.
struct AdVideo: View {
    let url: String
    let playing: Bool
    let onEnd: (() -> Void)?
    @StateObject private var model = VideoModel()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            PlayerLayerView(player: model.player)
            if model.ready {
                Button { model.toggleSound() } label: {
                    Image(systemName: model.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(8)
                        .background(.black.opacity(0.4), in: Circle())
                }
                .padding(8)
                .accessibilityLabel("Sound")
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: url) { await model.load(url) }
        .task(id: playing) {
            model.onEnd = onEnd
            model.setPlaying(playing)
        }
        .onAppear { model.onEnd = onEnd }
        .onDisappear { model.player.pause() }
    }
}

@MainActor
final class VideoModel: ObservableObject {
    let player = AVPlayer()
    @Published var ready = false
    @Published var muted = true
    var onEnd: (() -> Void)?
    private var wantPlay = false
    private var endObserver: NSObjectProtocol?

    init() {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        // ads must never stop the client's own music
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func load(_ url: String) async {
        guard let file = try? await MediaCache.shared.file(for: url) else { return }
        let item = AVPlayerItem(url: file)
        player.replaceCurrentItem(with: item)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.player.seek(to: .zero)
                if let onEnd = self.onEnd { onEnd() } else if self.wantPlay { self.player.play() } // single ad loops
            }
        }
        ready = true
        if wantPlay { player.play() }
    }

    func setPlaying(_ p: Bool) {
        wantPlay = p
        if p {
            player.seek(to: .zero)
            player.play()
        } else {
            player.pause()
        }
    }

    func toggleSound() {
        muted.toggle()
        player.isMuted = muted
        try? AVAudioSession.sharedInstance().setCategory(muted ? .ambient : .playback)
    }
}

/// AVPlayerLayer filling the card (aspect fill).
struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerUIView {
        let v = PlayerUIView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: PlayerUIView, context: Context) {
        uiView.playerLayer.player = player
    }
}

import SwiftUI

// Track card + detail page, same design as the Android app
// (app/lib/screens/client/track_design.dart).

/// One of three visible stages: China warehouse → Almaty → Abu Cargo pickup.
enum StepState { case pending, current, done, failed }

func stagesOf(_ s: TrackStatus) -> [StepState] {
    switch s {
    case .registered: return [.pending, .pending, .pending]
    case .china: return [.current, .pending, .pending]
    case .almaty: return [.done, .current, .pending]
    case .accepted: return [.done, .done, .current]
    case .ready, .issued: return [.done, .done, .done]
    case .sold: return [.done, .done, .failed]
    }
}

func statusText(_ s: TrackStatus) -> String { tr("st_\(s.rawValue)") }

/// "№70 · 3 шт · Место: 9Ш" — what the client needs at the pickup counter.
func pickupInfo(_ p: Package) -> String {
    var parts: [String] = []
    if p.listNo > 0 { parts.append("№\(p.listNo)") }
    parts.append(tr("pcs", ["n": p.pieces]))
    if !p.place.isEmpty { parts.append("\(tr("w_place")): \(p.place)") }
    if p.isPaid { parts.append(tr("paid")) }
    return parts.joined(separator: " · ")
}

struct StatusPill: View {
    let status: TrackStatus
    init(_ s: TrackStatus) { status = s }

    private var colors: (Color, Color) {
        switch status {
        case .registered, .issued: return (Brand.textSoft, Brand.tile)
        case .china: return (Brand.chinaText, Brand.chinaBg)
        case .almaty, .accepted: return (Brand.orangeText, Brand.orangeBg)
        case .ready: return (.white, Brand.green)
        case .sold: return (.white, Brand.red)
        }
    }

    var body: some View {
        Text(tr("pill_\(status.rawValue)"))
            .font(.system(size: 12, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(colors.0)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(colors.1, in: Capsule())
    }
}

/// ● — ● — ○ progress line.
struct StageDots: View {
    let status: TrackStatus
    init(_ s: TrackStatus) { status = s }

    private func color(_ s: StepState) -> Color {
        switch s {
        case .done: return Brand.green
        case .current: return Brand.orange
        case .failed: return Brand.red
        case .pending: return Brand.line
        }
    }

    private func line(_ next: StepState) -> some View {
        Rectangle()
            .fill(next == .pending ? Brand.line : next == .failed ? Brand.red : Brand.green)
            .frame(height: 3)
            .padding(.horizontal, 4)
    }

    var body: some View {
        let st = stagesOf(status)
        HStack(spacing: 0) {
            Circle().fill(color(st[0])).frame(width: 12, height: 12)
            line(st[1])
            Circle().fill(color(st[1])).frame(width: 12, height: 12)
            line(st[2])
            Circle().fill(color(st[2])).frame(width: 12, height: 12)
        }
    }
}

struct TrackCard: View {
    let t: Track
    let pkg: Package?

    var body: some View {
        let ready = t.status == .ready
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Brand.tile)
                .frame(width: 64, height: 64)
                .overlay(Image(systemName: "shippingbox").font(.system(size: 24)).foregroundStyle(Brand.textMuted))
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    // never cut the track code: shrink it a little on narrow phones
                    Text(prettyCode(t.code))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Brand.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatusPill(t.status)
                }
                StageDots(t.status).padding(.top, 8)
                Text(ready ? tr("waiting_pickup") : tr("route"))
                    .font(.system(size: 12))
                    .foregroundStyle(Brand.textMuted)
                    .padding(.top, 6)
                if ready, let pkg {
                    Text(pickupInfo(pkg))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Brand.green)
                        .padding(.top, 4)
                }
            }
        }
        .padding(14)
        .card(border: ready ? Brand.green : nil)
        .contentShape(Rectangle())
    }
}

// MARK: - Detail page

struct TrackDetailView: View {
    let code: String
    @EnvironmentObject private var store: ClientStore
    @Environment(\.dismiss) private var dismiss
    @State private var askDelete = false

    private var t: Track? { store.tracks?.first { $0.code == code } }

    var body: some View {
        Group {
            if let t {
                content(t, pkg: t.packageId.flatMap { store.packages[$0] })
            } else {
                // removed (or not loaded yet)
                ProgressView().task { if store.tracks != nil { dismiss() } }
            }
        }
        .background(Brand.bg)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Brand.blue, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func bannerColors(_ s: TrackStatus) -> (Color, Color) {
        switch s {
        case .ready: return (.white, Brand.green)
        case .china: return (Brand.chinaText, Brand.chinaBg)
        case .almaty, .accepted: return (Color(hex: 0x6E3305), Brand.orangeBg)
        case .sold: return (.white, Brand.red)
        default: return (Brand.text, Brand.tile)
        }
    }

    private func content(_ t: Track, pkg p: Package?) -> some View {
        let (fg, bg) = bannerColors(t.status)
        let st = stagesOf(t.status)
        let sub = ([tr("pieces", ["n": t.pieces])] + (p.map { ["\(kgStr($0.kg)) кг"] } ?? [])).joined(separator: " · ")
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // current status
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("now_status")).font(.system(size: 13))
                    Text(statusText(t.status)).font(.system(size: 22, weight: .bold))
                    Text(tr("hint_\(t.status.rawValue)")).font(.system(size: 13))
                }
                .foregroundStyle(fg)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(bg, in: RoundedRectangle(cornerRadius: 16))
                .padding(.bottom, 20)

                StepRow(n: 1, title: tr("stage_china"), state: st[0], date: shortDate(t.chinaAt),
                        desc: st[0] == .pending ? tr("step_wait") : tr("step_china_done"), last: false)
                StepRow(n: 2, title: tr("stage_almaty"), state: st[1], date: shortDate(t.almatyAt),
                        desc: st[1] == .pending ? tr("step_wait") : tr("step_almaty_done"), last: false)
                StepRow(n: 3, title: tr("stage_pickup"), state: st[2],
                        date: st[2] == .pending ? tr("soon") : shortDate(t.issuedAt ?? t.readyAt ?? t.acceptedAt),
                        desc: st[2] == .pending ? tr("step_pickup_wait") : statusText(t.status), last: true)

                // payment
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.status == .issued || (p?.isPaid ?? false) ? tr("paid") : tr("pay_on_pickup"))
                            .font(.system(size: 13)).foregroundStyle(Brand.textMuted)
                        if let p {
                            Text("\(money(p.price)) ₸").font(.system(size: 22, weight: .bold)).foregroundStyle(Brand.text)
                            if t.status == .ready {
                                Text(pickupInfo(p))
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(Brand.green)
                                    .padding(.top, 4)
                            }
                        } else {
                            Text(tr("price_after_weigh"))
                                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Brand.textSoft)
                        }
                    }
                    Spacer()
                    if let p { Text("\(kgStr(p.kg)) кг").font(.system(size: 13)).foregroundStyle(Brand.textMuted) }
                }
                .padding(16)
                .card()
                .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(prettyCode(t.code)).font(.system(size: 17, weight: .semibold))
                    Text(sub).font(.system(size: 12)).foregroundStyle(Brand.headerSub)
                }
                .foregroundStyle(.white)
            }
            // a track can be removed only while nothing has happened to it yet
            if t.status == .registered {
                ToolbarItem(placement: .primaryAction) {
                    Button { askDelete = true } label: { Image(systemName: "trash") }
                        .accessibilityLabel(tr("delete"))
                }
            }
        }
        .confirmationDialog(tr("delete_track_q", ["code": t.code]), isPresented: $askDelete, titleVisibility: .visible) {
            Button(tr("delete"), role: .destructive) {
                Task {
                    try? await Repo.deleteMyTrack(t.code)
                    dismiss()
                }
            }
            Button(tr("cancel"), role: .cancel) {}
        }
    }
}

private struct StepRow: View {
    let n: Int
    let title: String
    let state: StepState
    let date: String
    let desc: String
    let last: Bool

    @ViewBuilder private var circle: some View {
        switch state {
        case .done: filled(Brand.green, "checkmark")
        case .current:
            filled(Brand.orange, "house")
                .background(Circle().fill(Brand.orangeHalo).frame(width: 44, height: 44))
        case .failed: filled(Brand.red, "xmark")
        case .pending:
            Circle().strokeBorder(Color(hex: 0xC3CAD3), lineWidth: 3)
                .background(Circle().fill(.white))
                .frame(width: 32, height: 32)
        }
    }

    private func filled(_ c: Color, _ icon: String) -> some View {
        Circle().fill(c).frame(width: 32, height: 32)
            .overlay(Image(systemName: icon).font(.system(size: 14, weight: .bold)).foregroundStyle(.white))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                circle
                if !last {
                    Rectangle().fill(state == .done ? Brand.green : Brand.line).frame(width: 3)
                }
            }
            .frame(width: 32)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(n). \(title)")
                        .font(.system(size: 17, weight: state == .current ? .bold : .semibold))
                        .foregroundStyle(state == .current ? Brand.orangeText : state == .pending ? Brand.textSoft : Brand.text)
                    Spacer()
                    Text(date).font(.system(size: 13)).foregroundStyle(Brand.textMuted)
                }
                Text(desc).font(.system(size: 14)).foregroundStyle(Brand.textSoft)
            }
            .padding(.top, 4)
            .padding(.bottom, last ? 20 : 24)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

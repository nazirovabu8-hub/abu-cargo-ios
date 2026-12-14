import SwiftUI

// Small pieces shared by the assistant and admin screens.

func statusText(_ s: TrackStatus) -> String { tr("st_\(s.rawValue)") }

func statusColor(_ s: TrackStatus) -> Color {
    switch s {
    case .registered: return .gray
    case .china: return .indigo
    case .almaty: return .teal
    case .accepted: return Brand.blue
    case .ready: return Brand.green
    case .issued: return Brand.textMuted
    case .sold: return Brand.red
    }
}

struct StatusChip: View {
    let status: TrackStatus
    init(_ status: TrackStatus) { self.status = status }

    var body: some View {
        Text(statusText(status))
            .font(.caption.weight(.semibold))
            .foregroundStyle(statusColor(status))
            .multilineTextAlignment(.trailing)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(statusColor(status).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 150, alignment: .trailing)
    }
}

struct EmptyStateView: View {
    let text: String
    var icon = "tray"

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 48)).foregroundStyle(Color.black.opacity(0.26))
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

/// Loading, error or the content of a live list.
struct LiveContent<T, Content: View>: View {
    @ObservedObject var query: LiveQuery<T>
    let content: ([T]) -> Content

    init(query: LiveQuery<T>, @ViewBuilder content: @escaping ([T]) -> Content) {
        self.query = query
        self.content = content
    }

    var body: some View {
        if let e = query.error {
            EmptyStateView(text: "\(tr("error")): \(e)", icon: "exclamationmark.triangle")
        } else if let items = query.items {
            content(items)
        } else {
            ProgressView().controlSize(.large).padding(40).frame(maxWidth: .infinity)
        }
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt = tr("search")
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(prompt, text: $text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .fieldBox()
    }
}

extension View {
    /// White input box with a thin border.
    func fieldBox() -> some View {
        padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(Brand.line) }
    }
}

/// Text field with a small label above it.
struct LabeledField: View {
    let label: String
    @Binding var text: String
    var hint = ""
    var keyboard: UIKeyboardType = .default

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(Brand.textMuted).lineLimit(1).minimumScaleFactor(0.8)
            TextField(hint, text: $text)
                .keyboardType(keyboard)
                .autocorrectionDisabled()
                .fieldBox()
        }
    }
}

/// Big button like on Android.
struct BigButtonStyle: ButtonStyle {
    var color = Brand.blue
    var outlined = false

    func makeBody(configuration: Configuration) -> some View {
        Face(label: configuration.label, pressed: configuration.isPressed, color: color, outlined: outlined)
    }

    private struct Face<L: View>: View {
        let label: L
        let pressed: Bool
        let color: Color
        let outlined: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            label
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(outlined ? color : Color.white)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(outlined ? Color.white : color, in: RoundedRectangle(cornerRadius: 12))
                .overlay { if outlined { RoundedRectangle(cornerRadius: 12).stroke(color) } }
                .opacity(!isEnabled ? 0.45 : pressed ? 0.7 : 1)
                .contentShape(Rectangle())
        }
    }
}

/// Yes / No question before an important action.
struct Question: Identifiable {
    let id = UUID()
    let text: String
    let action: @MainActor () async -> Void
}

private struct QuestionModifier: ViewModifier {
    @Binding var question: Question?

    func body(content: Content) -> some View {
        content.alert(
            question?.text ?? "",
            isPresented: Binding(get: { question != nil }, set: { if !$0 { question = nil } }),
            presenting: question
        ) { q in
            Button(tr("no"), role: .cancel) {}
            Button(tr("yes")) { Task { await q.action() } }
        }
    }
}

extension View {
    func question(_ q: Binding<Question?>) -> some View { modifier(QuestionModifier(question: q)) }
}

extension Toast {
    static func ok(_ text: String) -> Toast { Toast(text: text, color: Brand.green) }
    static func bad(_ text: String) -> Toast { Toast(text: text, color: Brand.red) }
    static func fail(_ error: Error) -> Toast { bad("\(tr("error")): \(error.localizedDescription)") }
}

/// Hides the keyboard (number keyboards have no "done" key).
@MainActor func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

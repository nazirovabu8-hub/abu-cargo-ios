import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

/// Colors from the Abu Cargo design (same as app/lib/core/theme.dart).
enum Brand {
    static let blue = Color(hex: 0x1F6E9E)
    static let blueDark = Color(hex: 0x0F3F63)
    static let blueSoft = Color(hex: 0xCDE5F8)
    static let bg = Color(hex: 0xF4F6FA)
    static let text = Color(hex: 0x1B2430)
    static let textMuted = Color(hex: 0x5B6573)
    static let textSoft = Color(hex: 0x4A5462)
    static let headerSub = Color(hex: 0xE3EEF6)
    static let tile = Color(hex: 0xE4E8EE)
    static let line = Color(hex: 0xD5DAE1)

    static let green = Color(hex: 0x1E7B45)
    static let orange = Color(hex: 0xC2570C)
    static let orangeText = Color(hex: 0x8A3F06)
    static let orangeBg = Color(hex: 0xFDEBD7)
    static let orangeHalo = Color(hex: 0xFBD9B5)
    static let chinaText = Color(hex: 0x134B7A)
    static let chinaBg = Color(hex: 0xDCEBF7)
    static let red = Color(hex: 0xC62828)
}

struct CardStyle: ViewModifier {
    var border: Color? = nil
    func body(content: Content) -> some View {
        content
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                if let border {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(border, lineWidth: 2)
                }
            }
            .shadow(color: Color(red: 0.08, green: 0.12, blue: 0.2).opacity(0.08), radius: 2, y: 1)
    }
}

extension View {
    func card(border: Color? = nil) -> some View { modifier(CardStyle(border: border)) }
}

/// Short message at the bottom of the screen (like Android's SnackBar).
struct Toast: Equatable {
    var text: String
    var color: Color = Brand.text
}

struct ToastModifier: ViewModifier {
    @Binding var toast: Toast?
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let t = toast {
                Text(t.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(t.color, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal, 16).padding(.bottom, 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: t.text) {
                        try? await Task.sleep(nanoseconds: 3_500_000_000)
                        withAnimation { toast = nil }
                    }
                    .onTapGesture { withAnimation { toast = nil } }
            }
        }
        .animation(.easeInOut, value: toast)
    }
}

extension View {
    func toast(_ t: Binding<Toast?>) -> some View { modifier(ToastModifier(toast: t)) }
}

/// Opens WhatsApp with the given number.
func openWhatsApp(_ number: String) {
    let n = digitsOnly(number)
    guard !n.isEmpty, let url = URL(string: "https://wa.me/\(n)") else { return }
    UIApplication.shared.open(url)
}

/// Opens an ad link: a web address, or a phone number → WhatsApp.
func openAdLink(_ link: String) {
    let l = link.trimmingCharacters(in: .whitespaces)
    guard !l.isEmpty else { return }
    let phoneChars = CharacterSet(charactersIn: "+0123456789 -()")
    if l.unicodeScalars.allSatisfy(phoneChars.contains), digitsOnly(l).count >= 6 {
        return openWhatsApp(l)
    }
    if let url = URL(string: l.contains("://") ? l : "https://\(l)") { UIApplication.shared.open(url) }
}

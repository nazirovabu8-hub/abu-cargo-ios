import Foundation
import SwiftUI

/// Three languages, same texts as the Android app (see Strings.swift).
/// Use `tr("key", ["n": 5])`.
@MainActor
final class Lang: ObservableObject {
    static let shared = Lang()
    nonisolated static let supported = ["ru", "uz", "kk"]

    @Published private(set) var code: String

    private init() {
        if let saved = UserDefaults.standard.string(forKey: "lang"), Lang.supported.contains(saved) {
            code = saved
        } else {
            let sys = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "ru"
            code = Lang.supported.contains(sys) ? sys : "ru"
        }
    }

    func set(_ c: String) {
        guard Lang.supported.contains(c), c != code else { return }
        code = c
        UserDefaults.standard.set(c, forKey: "lang")
    }
}

/// Current language code, readable from any thread (UserDefaults is thread-safe).
private func currentLang() -> String {
    let c = UserDefaults.standard.string(forKey: "lang") ?? ""
    if Lang.supported.contains(c) { return c }
    let sys = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "ru"
    return Lang.supported.contains(sys) ? sys : "ru"
}

func tr(_ key: String, _ args: [String: Any] = [:]) -> String {
    let lang = currentLang()
    var s = Strings.table[lang]?[key] ?? Strings.table["ru"]?[key] ?? key
    for (k, v) in args { s = s.replacingOccurrences(of: "{\(k)}", with: "\(v)") }
    return s
}

/// 12500 → "12 500".
func money<T: BinaryFloatingPoint>(_ v: T) -> String { money(Int(v.rounded())) }
func money(_ v: Int) -> String {
    let s = String(abs(v))
    var out = ""
    for (i, ch) in s.enumerated() {
        if i > 0 && (s.count - i) % 3 == 0 { out.append(" ") }
        out.append(ch)
    }
    return v < 0 ? "-" + out : out
}

/// 3.0 → "3", 3.25 → "3.3" (same as the Android app).
func kgStr(_ v: Double) -> String {
    v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
}

/// "3 посылки в пути" with Russian plural forms.
func inTransitText(_ n: Int) -> String {
    switch currentLang() {
    case "uz": return "Йўлда \(n) та посилка"
    case "kk": return "Жолда \(n) сәлемдеме"
    default:
        let m10 = n % 10, m100 = n % 100
        let w = (m10 == 1 && m100 != 11) ? "посылка"
            : (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) ? "посылки" : "посылок"
        return "\(n) \(w) в пути"
    }
}

private let months: [String: [String]] = [
    "ru": ["янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"],
    "uz": ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"],
    "kk": ["қаң", "ақп", "нау", "сәу", "мам", "мау", "шіл", "там", "қыр", "қаз", "қар", "жел"],
]

/// "29.11.2026 14:05", or "—".
func dateStr(_ d: Date?) -> String {
    guard let d else { return "—" }
    let c = Calendar.current.dateComponents([.day, .month, .year, .hour, .minute], from: d)
    return String(format: "%02d.%02d.%d %02d:%02d", c.day ?? 0, c.month ?? 0, c.year ?? 0, c.hour ?? 0, c.minute ?? 0)
}

/// "2,5" or "2.5" → 2.5.
func parseDecimal(_ s: String) -> Double? {
    Double(s.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: "."))
}

/// "29 ноя".
func shortDate(_ d: Date?) -> String {
    guard let d else { return "" }
    let c = Calendar.current.dateComponents([.day, .month], from: d)
    let m = months[currentLang()] ?? months["ru"]!
    return "\(c.day ?? 0) \(m[(c.month ?? 1) - 1])"
}

import Foundation

// Client codes: first name in Latin letters + last 4 phone digits ("Абу" + "…4433" → "ABU4433").
// Latin only, because USB scanners type Cyrillic from a QR code unreliably.
// Same rules as app/lib/core/client_code.dart.

private let translit: [Character: String] = [
    // Russian
    "А": "A", "Б": "B", "В": "V", "Г": "G", "Д": "D", "Е": "E", "Ё": "YO", "Ж": "J", "З": "Z", "И": "I",
    "Й": "Y", "К": "K", "Л": "L", "М": "M", "Н": "N", "О": "O", "П": "P", "Р": "R", "С": "S", "Т": "T",
    "У": "U", "Ф": "F", "Х": "X", "Ц": "TS", "Ч": "CH", "Ш": "SH", "Щ": "SH", "Ъ": "", "Ы": "I", "Ь": "",
    "Э": "E", "Ю": "YU", "Я": "YA",
    // Uzbek Cyrillic
    "Ў": "O", "Қ": "Q", "Ғ": "G", "Ҳ": "H",
    // Kazakh
    "Ә": "A", "І": "I", "Ң": "N", "Ө": "O", "Ұ": "U", "Ү": "U", "Һ": "H",
]

/// "Абу Назиров" → "ABU", "Ўлмас" → "OLMAS".
func latinFirstName(_ name: String) -> String {
    let first = name.trimmingCharacters(in: .whitespacesAndNewlines)
        .split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    var s = ""
    for ch in first.uppercased() {
        if ("A"..."Z").contains(ch) { s.append(ch) } else { s += translit[ch] ?? "" }
    }
    if s.count > 10 { s = String(s.prefix(10)) }
    return s.isEmpty ? "CLIENT" : s
}

func digitsOnly(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }

func last4(_ phone: String) -> String {
    let d = digitsOnly(phone)
    return d.count >= 4 ? String(d.suffix(4)) : String(repeating: "0", count: 4 - d.count) + d
}

func baseClientCode(name: String, phone: String) -> String { latinFirstName(name) + last4(phone) }

/// ABU4433, ABU4433-2, ABU4433-3 …
func codeCandidates(_ base: String, max: Int = 20) -> [String] {
    [base] + (2...max).map { "\(base)-\($0)" }
}

// MARK: - Track codes (same as app/lib/core/parse.dart)

private let ruToLatin: [Character: Character] = [
    "Й": "Q", "Ц": "W", "У": "E", "К": "R", "Е": "T", "Н": "Y", "Г": "U", "Ш": "I", "Щ": "O", "З": "P",
    "Ф": "A", "Ы": "S", "В": "D", "А": "F", "П": "G", "Р": "H", "О": "J", "Л": "K", "Д": "L",
    "Я": "Z", "Ч": "X", "С": "C", "М": "V", "И": "B", "Т": "N", "Ь": "M",
]

/// A code typed on the Russian keyboard layout ("ОЕ55…") is turned back into Latin ("JT55…").
func fixKeyboardLayout(_ s: String) -> String {
    let up = s.uppercased()
    let hasCyr = up.contains { ("А"..."Я").contains($0) || $0 == "Ё" }
    let hasLat = up.contains { ("A"..."Z").contains($0) }
    guard hasCyr, !hasLat else { return up }
    return String(up.map { ruToLatin[$0] ?? $0 })
}

func normalizeTrack(_ raw: String) -> String {
    fixKeyboardLayout(raw.components(separatedBy: .whitespacesAndNewlines).joined())
}

/// 8–30 Latin letters/digits, e.g. JT5546927168258.
func isValidTrack(_ code: String) -> Bool {
    (8...30).contains(code.count) && code.allSatisfy { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
}

/// "JT5546927168258" → "JT 5546 9271 6825 8".
func prettyCode(_ c: String) -> String {
    let prefix = String(c.prefix { ("A"..."Z").contains($0) })
    let rest = Array(c.dropFirst(prefix.count))
    var groups: [String] = prefix.isEmpty ? [] : [prefix]
    stride(from: 0, to: rest.count, by: 4).forEach { groups.append(String(rest[$0..<min($0 + 4, rest.count)])) }
    return groups.joined(separator: " ")
}

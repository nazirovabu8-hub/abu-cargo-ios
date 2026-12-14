import Foundation

/// A list of track codes read from a .txt / .csv / .xlsx file.
/// Same rules as app/lib/core/parse.dart.
struct ParsedBatch {
    var code = ""
    private(set) var codes: [String] = [] // unique, in file order
    private(set) var pieces: [String: Int] = [:] // track code → how many times it appears
    private(set) var invalid: [String] = []

    var uniqueCount: Int { codes.count }
    var totalLines: Int { pieces.values.reduce(0, +) }
    var repeatedCount: Int { pieces.values.filter { $0 > 1 }.count }

    /// The batch code is the first line if it looks like one (K55-1114),
    /// otherwise the file name.
    init(lines: [String], fileName: String = "") {
        for raw in lines {
            // CSV: take the first non-empty cell
            let cells = raw.split(whereSeparator: { $0 == ";" || $0 == "," || $0 == "\t" })
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let v = normalizeTrack(cells.first(where: { !$0.isEmpty }) ?? raw)
            if v.isEmpty { continue }
            if code.isEmpty && codes.isEmpty && ParsedBatch.looksLikeBatchCode(v) {
                code = v
                continue
            }
            if isValidTrack(v) {
                if pieces[v] == nil { codes.append(v) }
                pieces[v, default: 0] += 1
            } else {
                invalid.append(raw.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        if code.isEmpty {
            var base = fileName.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map { String($0) } ?? ""
            if let dot = base.lastIndex(of: ".") { base = String(base[..<dot]) }
            code = base.uppercased()
        }
    }

    private static func looksLikeBatchCode(_ s: String) -> Bool {
        s.range(of: "^[A-Z]{1,4}[0-9]*-[0-9]+$", options: .regularExpression) != nil
    }
}

enum BatchFile {
    static func lines(_ data: Data, fileName: String) throws -> [String] {
        if fileName.lowercased().hasSuffix(".xlsx") { return try Xlsx.firstCells(data) }
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        return text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines)
    }
}

// MARK: - Excel

struct FileFormatError: LocalizedError {
    var errorDescription: String? { "xlsx" }
}

/// Reads the first non-empty cell of every row of an .xlsx file
/// (a zip archive with XML sheets inside).
enum Xlsx {
    static func firstCells(_ data: Data) throws -> [String] {
        let zip = try ZipReader(data)
        var shared: [String] = []
        if let xml = try zip.read("xl/sharedStrings.xml") {
            let p = SharedStringsParser()
            p.run(xml)
            shared = p.items
        }
        let sheets = zip.names
            .filter { $0.hasPrefix("xl/worksheets/") && $0.hasSuffix(".xml") }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        guard !sheets.isEmpty else { throw FileFormatError() }
        var out: [String] = []
        for name in sheets {
            guard let xml = try zip.read(name) else { continue }
            let p = SheetParser(shared: shared)
            p.run(xml)
            out += p.rows
        }
        return out
    }
}

private final class SharedStringsParser: NSObject, XMLParserDelegate {
    var items: [String] = []
    private var item = ""
    private var inText = false
    private var inPhonetic = false

    func run(_ d: Data) {
        let p = XMLParser(data: d)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "si": item = ""
        case "rPh": inPhonetic = true
        case "t": inText = !inPhonetic
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inText { item += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "si": items.append(item)
        case "rPh": inPhonetic = false
        case "t": inText = false
        default: break
        }
    }
}

private final class SheetParser: NSObject, XMLParserDelegate {
    var rows: [String] = []
    private let shared: [String]
    private var first: String?
    private var type = "n"
    private var value = ""
    private var inValue = false

    init(shared: [String]) {
        self.shared = shared
        super.init()
    }

    func run(_ d: Data) {
        let p = XMLParser(data: d)
        p.delegate = self
        p.parse()
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        switch elementName {
        case "row": first = nil
        case "c":
            type = attributeDict["t"] ?? "n"
            value = ""
        case "v", "t": inValue = true
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue { value += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        switch elementName {
        case "v", "t": inValue = false
        case "c":
            let text = cellText().trimmingCharacters(in: .whitespacesAndNewlines)
            if first == nil, !text.isEmpty { first = text }
        case "row":
            if let first { rows.append(first) }
            first = nil
        default: break
        }
    }

    private func cellText() -> String {
        if type == "s" {
            guard let i = Int(value.trimmingCharacters(in: .whitespaces)), shared.indices.contains(i) else { return "" }
            return shared[i]
        }
        // Excel may write long numbers as 4.6584754355779E+14
        if type == "n", Int(value) == nil, let d = Double(value), d == d.rounded(), abs(d) < 9e15 {
            return String(Int(d))
        }
        return value
    }
}

/// Minimal zip reader: stored and deflated entries.
struct ZipReader {
    private struct Entry {
        let method: Int
        let size: Int
        let offset: Int
    }

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]
    var names: [String] { Array(entries.keys) }

    init(_ data: Data) throws {
        bytes = [UInt8](data)
        guard bytes.count >= 22 else { throw FileFormatError() }
        // "end of central directory" record, near the end of the file
        var end = bytes.count - 22
        while end >= 0 && u32(end) != 0x0605_4B50 { end -= 1 }
        guard end >= 0 else { throw FileFormatError() }
        let count = u16(end + 10)
        var p = u32(end + 16)
        for _ in 0..<count {
            guard p + 46 <= bytes.count, u32(p) == 0x0201_4B50 else { throw FileFormatError() }
            let nameLength = u16(p + 28)
            guard p + 46 + nameLength <= bytes.count else { throw FileFormatError() }
            let name = String(decoding: bytes[(p + 46)..<(p + 46 + nameLength)], as: UTF8.self)
            entries[name] = Entry(method: u16(p + 10), size: u32(p + 20), offset: u32(p + 42))
            p += 46 + nameLength + u16(p + 30) + u16(p + 32)
        }
    }

    func read(_ name: String) throws -> Data? {
        guard let e = entries[name] else { return nil }
        guard e.offset + 30 <= bytes.count else { throw FileFormatError() }
        let start = e.offset + 30 + u16(e.offset + 26) + u16(e.offset + 28)
        guard start + e.size <= bytes.count else { throw FileFormatError() }
        let raw = Data(bytes[start..<(start + e.size)])
        switch e.method {
        case 0: return raw
        case 8:
            let plain = try NSData(data: raw).decompressed(using: .zlib) // raw deflate
            return plain as Data
        default: throw FileFormatError()
        }
    }

    private func u16(_ i: Int) -> Int { Int(bytes[i]) | (Int(bytes[i + 1]) << 8) }
    private func u32(_ i: Int) -> Int { u16(i) | (u16(i + 2) << 16) }
}

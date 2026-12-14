import Foundation

/// Kazakhstan time (UTC+5), no matter which time zone the phone uses.
enum KzTime {
    private static let offset = 5 * 3600
    private static let daySeconds: TimeInterval = 86400

    /// Calendar day in Kazakhstan, as days since 1970.
    static func day(_ d: Date = Date()) -> Int {
        Int(((d.timeIntervalSince1970 + TimeInterval(offset)) / daySeconds).rounded(.down))
    }

    static func start(ofDay day: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(day) * daySeconds - TimeInterval(offset))
    }

    static func hour(_ d: Date) -> Int { parts(d).hour ?? 0 }

    /// "23.11.2026".
    static func dayText(_ day: Int) -> String {
        let c = parts(start(ofDay: day))
        return String(format: "%02d.%02d.%d", c.day ?? 0, c.month ?? 0, c.year ?? 0)
    }

    /// "14:05".
    static func timeText(_ d: Date?) -> String {
        guard let d else { return "—" }
        let c = parts(d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func parts(_ d: Date) -> DateComponents {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: offset)!
        return cal.dateComponents([.day, .month, .year, .hour, .minute], from: d)
    }
}

/// One received payment.
struct CashEntry: Identifiable {
    let package: Package
    let remote: Bool
    let at: Date?
    let by: String
    let amount: Int
    var id: String { package.id + (remote ? "-r" : "-c") }
}

/// Money received in a period. Every payment counts once, on the day the money
/// came in: cash when the goods were handed over, remote on the payment day.
/// Same rules as app/lib/core/cash.dart.
struct CashReport {
    let entries: [CashEntry]

    init(issued: [Package], paid: [Package]) {
        let cash = issued.filter { $0.status == "issued" && !$0.isPaid }.map { p in
            CashEntry(package: p, remote: false, at: p.issuedAt, by: p.issuedBy ?? "", amount: p.paidAmount ?? p.price)
        }
        let remote = paid.filter { $0.isPaid }.map { p in
            CashEntry(package: p, remote: true, at: p.paidAt, by: p.paidBy ?? "", amount: p.paidAmount ?? p.price)
        }
        entries = (cash + remote).sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
    }

    var cash: Int { entries.filter { !$0.remote }.reduce(0) { $0 + $1.amount } }
    var remote: Int { entries.filter { $0.remote }.reduce(0) { $0 + $1.amount } }
    var total: Int { cash + remote }

    struct StaffSum: Identifiable {
        let id: String // employee uid
        var cash = 0
        var remote = 0
    }

    var byStaff: [StaffSum] {
        var out: [StaffSum] = []
        for e in entries {
            if !out.contains(where: { $0.id == e.by }) { out.append(StaffSum(id: e.by)) }
            guard let i = out.firstIndex(where: { $0.id == e.by }) else { continue }
            if e.remote { out[i].remote += e.amount } else { out[i].cash += e.amount }
        }
        return out
    }
}

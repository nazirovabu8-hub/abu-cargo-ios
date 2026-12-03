import FirebaseFirestore
import Foundation

/// registered → china → almaty → accepted → ready → issued
///                                              └→ sold (not picked up in time)
enum TrackStatus: String, CaseIterable, Comparable {
    case registered, china, almaty, accepted, ready, issued, sold

    var order: Int { TrackStatus.allCases.firstIndex(of: self)! }
    static func < (a: TrackStatus, b: TrackStatus) -> Bool { a.order < b.order }

    init(raw: String?) { self = TrackStatus(rawValue: raw ?? "") ?? .registered }
}

enum Role: String {
    case client, assistant, admin
    init(raw: String?) { self = Role(rawValue: raw ?? "") ?? .client }
}

private func date(_ v: Any?) -> Date? { (v as? Timestamp)?.dateValue() }
private func int(_ v: Any?, _ def: Int = 0) -> Int {
    if let i = v as? Int { return i }
    if let n = v as? NSNumber { return n.intValue }
    if let d = v as? Double { return Int(d) }
    return def
}
private func double(_ v: Any?) -> Double {
    if let d = v as? Double { return d }
    if let n = v as? NSNumber { return n.doubleValue }
    return 0
}

struct AppUser: Equatable {
    let uid: String
    let code: String // e.g. ABU4433 (older clients: AB-0001)
    let name: String
    let phone: String
    let email: String
    let lang: String
    let role: Role

    var isStaff: Bool { role != .client }

    init(uid: String, data m: [String: Any]) {
        self.uid = uid
        code = m["code"] as? String ?? ""
        name = m["name"] as? String ?? ""
        phone = m["phone"] as? String ?? ""
        email = m["email"] as? String ?? ""
        lang = m["lang"] as? String ?? "ru"
        role = Role(raw: m["role"] as? String)
    }
}

struct Track: Identifiable, Equatable {
    var id: String { code }
    let code: String
    let owner: String?
    let pieces: Int
    let status: TrackStatus
    let packageId: String?
    let createdAt: Date?
    let updatedAt: Date?
    let chinaAt: Date?
    let almatyAt: Date?
    let acceptedAt: Date?
    let readyAt: Date?
    let issuedAt: Date?

    init(code: String, data m: [String: Any]) {
        self.code = code
        owner = m["owner"] as? String
        pieces = int(m["pieces"], 1)
        status = TrackStatus(raw: m["status"] as? String)
        packageId = m["packageId"] as? String
        createdAt = date(m["createdAt"])
        updatedAt = date(m["updatedAt"])
        chinaAt = date(m["chinaAt"])
        almatyAt = date(m["almatyAt"])
        acceptedAt = date(m["acceptedAt"])
        readyAt = date(m["readyAt"])
        issuedAt = date(m["issuedAt"])
    }

    /// For tests and previews.
    init(code: String, status: TrackStatus) {
        self.init(code: code, data: ["status": status.rawValue])
    }
}

/// One client's weighed bundle of tracks, waiting for pickup.
struct Package: Identifiable, Equatable {
    let id: String
    let tracks: [String]
    let kg: Double
    let price: Int
    let status: String // ready | issued | sold
    let readyAt: Date?
    let issuedAt: Date?
    let listNo: Int // number in the pickup list (70, 71 …)
    let place: String // where it lies in the warehouse: "3", "9Ш"
    let pieces: Int
    let paidAt: Date?

    var isPaid: Bool { paidAt != nil }

    init(id: String, data m: [String: Any]) {
        self.id = id
        tracks = m["tracks"] as? [String] ?? []
        kg = double(m["kg"])
        price = int(m["price"])
        status = m["status"] as? String ?? "ready"
        readyAt = date(m["readyAt"])
        issuedAt = date(m["issuedAt"])
        listNo = int(m["listNo"])
        place = m["place"] as? String ?? ""
        pieces = int(m["pieces"], tracks.count)
        paidAt = date(m["paidAt"])
    }

    init(id: String = "p", readyAt: Date?, paidAt: Date? = nil) {
        var m: [String: Any] = [:]
        if let readyAt { m["readyAt"] = Timestamp(date: readyAt) }
        if let paidAt { m["paidAt"] = Timestamp(date: paidAt) }
        self.init(id: id, data: m)
    }

    /// Whole days since the package became ready. Kazakhstan time (UTC+5);
    /// day 1 is the day after; a new day starts at 06:00.
    /// Same rule as the Android app and functions/reminder.js.
    func daysWaiting(_ now: Date = Date()) -> Int {
        guard let readyAt else { return 0 }
        let hour: Int64 = 3_600_000, day = 24 * hour, tz = 5 * hour, dayStart = 6 * hour
        let n = Int64(now.timeIntervalSince1970 * 1000)
        let r = Int64(readyAt.timeIntervalSince1970 * 1000)
        return Int(floorDiv(n + tz, day) - floorDiv(r + tz - dayStart, day))
    }

    private func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}

struct AppSettings: Equatable {
    var pricePerKg = 1700
    var whatsapp = ""
    var holdDays = 4

    init() {}
    init(data m: [String: Any]?) {
        pricePerKg = int(m?["pricePerKg"], 1700)
        whatsapp = m?["whatsapp"] as? String ?? ""
        holdDays = int(m?["holdDays"], 4)
    }
}

/// Advertisement banner on the client's main screen (`ads/{id}`).
struct Ad: Identifiable, Equatable {
    let id: String
    let title: String
    let text: String
    let color: UInt32 // ARGB
    let link: String // https://… or a WhatsApp number; empty = no button
    let button: String
    let createdAt: Date?
    let media: String // download URL of a picture or video
    let mediaType: String // image | video

    var hasMedia: Bool { !media.isEmpty }
    var isVideo: Bool { hasMedia && mediaType == "video" }
    var hasLink: Bool { !link.trimmingCharacters(in: .whitespaces).isEmpty }

    init(id: String, data m: [String: Any]) {
        self.id = id
        title = m["title"] as? String ?? ""
        text = m["text"] as? String ?? ""
        color = UInt32(truncatingIfNeeded: int(m["color"], 0xFF1F6E9E))
        link = m["link"] as? String ?? ""
        button = m["button"] as? String ?? ""
        createdAt = date(m["createdAt"])
        media = m["media"] as? String ?? ""
        mediaType = m["mediaType"] as? String ?? ""
    }
}

enum AddTrackResult { case added, claimed, alreadyMine, ownedByOther, invalid }

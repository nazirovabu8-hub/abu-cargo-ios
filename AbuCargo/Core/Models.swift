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

enum Role: String, CaseIterable {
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

struct AppUser: Identifiable, Equatable {
    var id: String { uid }
    let uid: String
    let code: String // e.g. ABU4433 (older clients: AB-0001)
    let name: String
    let phone: String
    let email: String
    let lang: String
    let role: Role

    var isStaff: Bool { role != .client }
    var isAdmin: Bool { role == .admin }

    init(uid: String, data m: [String: Any]) {
        self.uid = uid
        code = m["code"] as? String ?? ""
        name = m["name"] as? String ?? ""
        phone = m["phone"] as? String ?? ""
        email = m["email"] as? String ?? ""
        lang = m["lang"] as? String ?? "ru"
        role = Role(raw: m["role"] as? String)
    }

    func with(role: Role) -> AppUser {
        AppUser(uid: uid, data: [
            "code": code, "name": name, "phone": phone, "email": email, "lang": lang, "role": role.rawValue,
        ])
    }
}

struct Track: Identifiable, Equatable {
    var id: String { code }
    let code: String
    let owner: String?
    let ownerCode: String
    let ownerName: String
    let batch: String?
    let notInBatch: Bool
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
        ownerCode = m["ownerCode"] as? String ?? ""
        ownerName = m["ownerName"] as? String ?? ""
        batch = m["batch"] as? String
        notInBatch = m["notInBatch"] as? Bool ?? false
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
    let owner: String
    let ownerCode: String
    let ownerName: String
    let tracks: [String]
    let kg: Double
    let price: Int
    let status: String // ready | issued | sold
    let readyAt: Date?
    let issuedAt: Date?
    let listNo: Int // number in the pickup list (70, 71 …)
    let place: String // where it lies in the warehouse: "3", "9Ш"
    let pieces: Int
    let paidAt: Date? // set when the client paid remotely
    let paidAmount: Int? // money actually received (a later price edit does not change it)
    let paidBy: String?
    let issuedBy: String?

    var isPaid: Bool { paidAt != nil }
    /// Place as staff wrote it, or the number of pieces.
    var placeText: String { place.isEmpty ? "\(pieces)" : place }

    init(id: String, data m: [String: Any]) {
        self.id = id
        owner = m["owner"] as? String ?? ""
        ownerCode = m["ownerCode"] as? String ?? ""
        ownerName = m["ownerName"] as? String ?? ""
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
        paidAmount = m["paid"] == nil ? nil : int(m["paid"])
        paidBy = m["paidBy"] as? String
        issuedBy = m["issuedBy"] as? String
    }

    /// For tests and previews.
    init(id: String = "p", readyAt: Date?, paidAt: Date? = nil, issuedAt: Date? = nil, data: [String: Any] = [:]) {
        var m = data
        if let issuedAt { m["issuedAt"] = Timestamp(date: issuedAt) }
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

    /// Overdue only after 15:00 (Kazakhstan time) on the last day. Paid goods are never overdue.
    func isOverdue(_ now: Date = Date(), holdDays: Int) -> Bool {
        if isPaid { return false }
        let d = daysWaiting(now)
        if d != holdDays { return d > holdDays }
        return KzTime.hour(now) >= 15
    }

    private func floorDiv(_ a: Int64, _ b: Int64) -> Int64 {
        let q = a / b
        return (a % b != 0 && (a < 0) != (b < 0)) ? q - 1 : q
    }
}

/// One uploaded list of track codes from China, e.g. K55-1114.
struct Batch: Identifiable, Equatable {
    let id: String
    let code: String
    let count: Int
    let pieces: Int
    let chinaKg: Double
    let status: TrackStatus
    let createdAt: Date?

    init(id: String, data m: [String: Any]) {
        self.id = id
        code = m["code"] as? String ?? id
        count = int(m["count"])
        pieces = int(m["pieces"])
        chinaKg = double(m["chinaKg"])
        status = TrackStatus(raw: m["status"] as? String ?? "china")
        createdAt = date(m["createdAt"])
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
    let mediaPath: String // Firebase Storage path, e.g. ads/{id}/1732791234.mp4
    let active: Bool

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
        mediaPath = m["mediaPath"] as? String ?? ""
        active = m["active"] as? Bool ?? true
    }
}

enum AddTrackResult { case added, claimed, alreadyMine, ownedByOther, invalid }

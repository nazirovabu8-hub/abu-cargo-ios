import FirebaseFirestore
import FirebaseStorage
import Foundation

enum ScanKind { case accepted, acceptedNoBatch, duplicate, late, invalid }

/// Result of a warehouse scan; `track` is the track before the scan.
struct ScanResult: Identifiable {
    let id = UUID()
    let kind: ScanKind
    let code: String
    var track: Track? = nil
}

/// A picture or video the admin picked for an ad, not uploaded yet.
struct AdUpload {
    let data: Data
    let isVideo: Bool
    var ext: String { isVideo ? "mp4" : "jpg" }
    var contentType: String { isVideo ? "video/mp4" : "image/jpeg" }
}

/// Work of the assistant and the admin. Same documents and rules as the
/// Android app (app/lib/core/repo.dart), so both can be used side by side.
extension Repo {
    static var batches: CollectionReference { db.collection("batches") }
    static var listCounter: DocumentReference { db.collection("counters").document("pickupList") }

    static var acceptedQuery: Query { tracks.whereField("status", isEqualTo: TrackStatus.accepted.rawValue) }
    static var readyQuery: Query { packages.whereField("status", isEqualTo: "ready") }

    static func paidSinceQuery(_ d: Date) -> Query {
        packages.whereField("paidAt", isGreaterThanOrEqualTo: Timestamp(date: d))
    }

    static func rangeQuery(_ field: String, from: Date, to: Date) -> Query {
        packages.whereField(field, isGreaterThanOrEqualTo: Timestamp(date: from))
            .whereField(field, isLessThan: Timestamp(date: to))
    }

    private static func inTransaction<T>(_ body: @escaping (Transaction) throws -> T) async throws -> T {
        let r = try await db.runTransaction { tx, errorPointer -> Any? in
            do {
                return try body(tx)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        guard let v = r as? T else { throw CocoaError(.coderInvalidValue) }
        return v
    }

    private static func asTrack(_ d: DocumentSnapshot) -> Track? {
        d.exists ? Track(code: d.documentID, data: d.data() ?? [:]) : nil
    }

    private static func asInt(_ v: Any?, _ def: Int) -> Int { (v as? NSNumber)?.intValue ?? def }

    // MARK: warehouse scan

    /// Marks a track as accepted. Repeated scans change nothing.
    static func scan(_ raw: String) async throws -> ScanResult {
        let code = normalizeTrack(raw)
        guard isValidTrack(code) else { return ScanResult(kind: .invalid, code: code) }
        let me = try uid()
        let ref = tracks.document(code)
        return try await inTransaction { tx -> ScanResult in
            let d = try tx.getDocument(ref)
            if let t = asTrack(d) {
                if t.status == .accepted { return ScanResult(kind: .duplicate, code: code, track: t) }
                if t.status > .accepted { return ScanResult(kind: .late, code: code, track: t) }
                var m: [String: Any] = [
                    "status": TrackStatus.accepted.rawValue,
                    "prevStatus": t.status.rawValue,
                    "acceptedAt": FieldValue.serverTimestamp(),
                    "acceptedBy": me,
                    "updatedAt": FieldValue.serverTimestamp(),
                ]
                if t.batch == nil { m["notInBatch"] = true }
                tx.updateData(m, forDocument: ref)
                return ScanResult(kind: t.batch == nil ? .acceptedNoBatch : .accepted, code: code, track: t)
            }
            let m: [String: Any] = [
                "status": TrackStatus.accepted.rawValue,
                "prevStatus": NSNull(),
                "notInBatch": true,
                "pieces": 1,
                "acceptedAt": FieldValue.serverTimestamp(),
                "acceptedBy": me,
                "createdAt": FieldValue.serverTimestamp(),
                "updatedAt": FieldValue.serverTimestamp(),
            ]
            tx.setData(m, forDocument: ref)
            return ScanResult(kind: .acceptedNoBatch, code: code)
        }
    }

    /// Reverts an accidental scan (only while the track is still "accepted").
    static func undoScan(_ code: String) async throws {
        let ref = tracks.document(code)
        _ = try await inTransaction { tx -> Bool in
            let d = try tx.getDocument(ref)
            guard let t = asTrack(d), t.status == .accepted else { return false }
            let prev = d.data()?["prevStatus"] as? String
            if prev == nil && t.owner == nil {
                // created by this scan and nobody owns it: remove completely
                tx.deleteDocument(ref)
                return true
            }
            let m: [String: Any] = [
                "status": prev ?? TrackStatus.registered.rawValue,
                "acceptedAt": FieldValue.delete(),
                "acceptedBy": FieldValue.delete(),
                "updatedAt": FieldValue.serverTimestamp(),
            ]
            tx.updateData(m, forDocument: ref)
            return true
        }
    }

    static func assignOwner(_ code: String, to c: AppUser) async throws {
        let m: [String: Any] = [
            "owner": c.uid, "ownerCode": c.code, "ownerName": c.name, "updatedAt": FieldValue.serverTimestamp(),
        ]
        try await tracks.document(code).updateData(m)
    }

    static func findTrack(_ raw: String) async throws -> Track? {
        let code = normalizeTrack(raw)
        guard isValidTrack(code) else { return nil }
        return asTrack(try await tracks.document(code).getDocument())
    }

    // MARK: weighing and pickup

    /// Bundles the client's accepted tracks into one package that is ready for
    /// pickup and gives it the next number of the pickup list (70, 71 …).
    static func makePackage(_ list: [Track], kg: Double, price: Int, place: String) async throws -> Int {
        guard let t = list.first, let owner = t.owner else { throw RepoError.notSignedIn }
        let me = try uid()
        let pieces = list.reduce(0) { $0 + $1.pieces }
        let counter = listCounter
        let ref = packages.document()
        return try await inTransaction { tx -> Int in
            let no = asInt(try tx.getDocument(counter).data()?["next"], 1)
            tx.setData(["next": no + 1], forDocument: counter)
            let m: [String: Any] = [
                "owner": owner,
                "ownerCode": t.ownerCode,
                "ownerName": t.ownerName,
                "tracks": list.map { $0.code },
                "kg": kg,
                "price": price,
                "place": place.isEmpty ? "\(pieces)" : place,
                "pieces": pieces,
                "listNo": no,
                "status": "ready",
                "readyAt": FieldValue.serverTimestamp(),
                "weighedBy": me,
                "remindersSent": 0,
            ]
            tx.setData(m, forDocument: ref)
            for x in list {
                let u: [String: Any] = [
                    "status": TrackStatus.ready.rawValue,
                    "packageId": ref.documentID,
                    "readyAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(),
                ]
                tx.updateData(u, forDocument: tracks.document(x.code))
            }
            return no
        }
    }

    static func updatePackage(_ id: String, kg: Double, place: String, price: Int) async throws {
        let m: [String: Any] = ["kg": kg, "place": place.trimmingCharacters(in: .whitespaces), "price": price]
        try await packages.document(id).updateData(m)
    }

    static func nextListNo() async throws -> Int {
        asInt(try await listCounter.getDocument().data()?["next"], 1)
    }

    static func resetListNo(_ start: Int) async throws { try await listCounter.setData(["next": start]) }

    static func readyPackages(of owner: String) async throws -> [Package] {
        try await loadPackages(packages.whereField("owner", isEqualTo: owner)).filter { $0.status == "ready" }
    }

    /// Client paid remotely; the goods stay in the warehouse until pickup.
    static func markPaid(_ list: [Package]) async throws {
        let me = try uid()
        let b = db.batch()
        for p in list {
            let m: [String: Any] = ["paid": p.price, "paidAt": FieldValue.serverTimestamp(), "paidBy": me]
            b.updateData(m, forDocument: packages.document(p.id))
        }
        try await b.commit()
    }

    static func unmarkPaid(_ list: [Package]) async throws {
        let b = db.batch()
        for p in list {
            let m: [String: Any] = [
                "paid": FieldValue.delete(), "paidAt": FieldValue.delete(), "paidBy": FieldValue.delete(),
            ]
            b.updateData(m, forDocument: packages.document(p.id))
        }
        try await b.commit()
    }

    static func issue(_ list: [Package]) async throws { try await finish(list, "issued") }
    static func sell(_ p: Package) async throws { try await finish([p], "sold") }

    private static func finish(_ list: [Package], _ status: String) async throws {
        let me = try uid()
        let b = db.batch()
        for p in list {
            var m: [String: Any] = ["status": status, "issuedAt": FieldValue.serverTimestamp(), "issuedBy": me]
            if status == "issued" && !p.isPaid { m["paid"] = p.price }
            b.updateData(m, forDocument: packages.document(p.id))
            for c in p.tracks {
                let u: [String: Any] = [
                    "status": status,
                    "issuedAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(),
                ]
                b.updateData(u, forDocument: tracks.document(c))
            }
        }
        try await b.commit()
    }

    // MARK: clients

    static func user(_ id: String) async throws -> AppUser? {
        guard !id.isEmpty else { return nil }
        let d = try await users.document(id).getDocument()
        return d.exists ? AppUser(uid: d.documentID, data: d.data() ?? [:]) : nil
    }

    /// "AB-0001", "AB1" or just "1" → "AB-0001" (codes of older clients).
    static func oldStyleCode(_ s: String) -> String? {
        let up = s.uppercased()
        guard up.range(of: "^(AB-?)?[0-9]{1,6}$", options: .regularExpression) != nil else { return nil }
        let d = digitsOnly(up)
        return "AB-" + String(repeating: "0", count: max(0, 4 - d.count)) + d
    }

    static func findClient(code raw: String) async throws -> AppUser? {
        let norm = normalizeTrack(raw)
        guard !norm.isEmpty else { return nil }
        for c in [norm, oldStyleCode(norm)].compactMap({ $0 }) {
            let q = try await users.whereField("code", isEqualTo: c).limit(to: 1).getDocuments()
            if let d = q.documents.first { return AppUser(uid: d.documentID, data: d.data()) }
        }
        return nil
    }

    /// One page of users, newest first. The cursor is nil on the last page.
    static func clientsPage(after: DocumentSnapshot?) async throws -> (list: [AppUser], cursor: DocumentSnapshot?) {
        let limit = 50
        var q: Query = users.order(by: "createdAt", descending: true).limit(to: limit)
        if let after { q = q.start(afterDocument: after) }
        let docs = try await q.getDocuments().documents
        return (docs.map { AppUser(uid: $0.documentID, data: $0.data()) }, docs.count < limit ? nil : docs.last)
    }

    /// Search by client code, phone or the beginning of the name.
    static func searchClients(_ raw: String) async throws -> [AppUser] {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        var queries: [Query] = []
        func prefix(_ field: String, _ p: String) {
            queries.append(users.whereField(field, isGreaterThanOrEqualTo: p)
                .whereField(field, isLessThan: p + "\u{F8FF}"))
        }
        let digits = digitsOnly(q)
        let old = oldStyleCode(q.replacingOccurrences(of: " ", with: ""))
        if let old { queries.append(users.whereField("code", isEqualTo: old)) }
        let asCode = normalizeTrack(q)
        if asCode.range(of: "^[A-Z]{2,}[0-9]{0,4}(-[0-9]+)?$", options: .regularExpression) != nil {
            prefix("code", asCode)
        }
        if digits.count >= 4 {
            // phones are stored as typed, usually "+7…": try the common shapes
            let tail = digits.hasPrefix("8") || digits.hasPrefix("7") ? String(digits.dropFirst()) : digits
            for p in Set([q, "+" + digits, "+7" + tail, "8" + tail, digits]) { prefix("phone", p) }
        }
        if old == nil, q.range(of: "[^0-9\\s+()-]", options: .regularExpression) != nil {
            let capital = q.prefix(1).uppercased() + String(q.dropFirst())
            for p in Set([q, capital, q.lowercased()]) { prefix("name", p) }
        }
        var found: [String: AppUser] = [:]
        for query in queries {
            for d in try await query.limit(to: 20).getDocuments().documents {
                found[d.documentID] = AppUser(uid: d.documentID, data: d.data())
            }
        }
        return found.values.sorted { $0.code < $1.code }
    }

    static func setRole(_ id: String, _ role: Role) async throws {
        try await users.document(id).updateData(["role": role.rawValue])
    }

    static func tracksOfOwner(_ id: String) async throws -> [Track] { try await loadTracks("owner", id) }
    static func tracksOfBatch(_ code: String) async throws -> [Track] { try await loadTracks("batch", code) }

    private static func loadTracks(_ field: String, _ value: String) async throws -> [Track] {
        let q = try await tracks.whereField(field, isEqualTo: value).getDocuments()
        return q.documents.map { Track(code: $0.documentID, data: $0.data()) }.sorted { $0.status < $1.status }
    }

    // MARK: batches

    /// Uploads a list of tracks. Never moves a track backwards and never
    /// changes its owner.
    static func upload(_ p: ParsedBatch, status: TrackStatus, chinaKg: Double,
                       progress: @escaping @MainActor (Int) -> Void) async throws -> Int {
        let codes = p.codes
        var existing: [String: TrackStatus] = [:]
        for i in stride(from: 0, to: codes.count, by: 30) {
            let part = Array(codes[i..<min(i + 30, codes.count)])
            let q = try await tracks.whereField(FieldPath.documentID(), in: part).getDocuments()
            for d in q.documents { existing[d.documentID] = TrackStatus(raw: d.data()["status"] as? String) }
            await progress((i + part.count) / 2)
        }
        let stamp = status == .china ? "chinaAt" : "almatyAt"
        for i in stride(from: 0, to: codes.count, by: 400) {
            let part = Array(codes[i..<min(i + 400, codes.count)])
            let b = db.batch()
            for c in part {
                var m: [String: Any] = [
                    "batch": p.code, "pieces": p.pieces[c] ?? 1, "updatedAt": FieldValue.serverTimestamp(),
                ]
                let current = existing[c]
                if current.map({ $0 < status }) ?? true {
                    m["status"] = status.rawValue
                    m[stamp] = FieldValue.serverTimestamp()
                }
                if current == nil { m["createdAt"] = FieldValue.serverTimestamp() }
                b.setData(m, forDocument: tracks.document(c), merge: true)
            }
            try await b.commit()
            await progress((codes.count + i + part.count) / 2)
        }
        let m: [String: Any] = [
            "code": p.code,
            "count": p.uniqueCount,
            "pieces": p.totalLines,
            "chinaKg": chinaKg,
            "status": status.rawValue,
            "createdAt": FieldValue.serverTimestamp(),
        ]
        try await batches.document(p.code).setData(m, merge: true)
        return codes.count
    }

    /// Moves the batch and its tracks to "almaty".
    static func markBatchAlmaty(_ batch: Batch) async throws -> Int {
        let todo = try await tracksOfBatch(batch.code).filter { $0.status < .almaty }
        for i in stride(from: 0, to: todo.count, by: 400) {
            let b = db.batch()
            for t in todo[i..<min(i + 400, todo.count)] {
                let m: [String: Any] = [
                    "status": TrackStatus.almaty.rawValue,
                    "almatyAt": FieldValue.serverTimestamp(),
                    "updatedAt": FieldValue.serverTimestamp(),
                ]
                b.updateData(m, forDocument: tracks.document(t.code))
            }
            try await b.commit()
        }
        try await batches.document(batch.id).updateData(["status": TrackStatus.almaty.rawValue])
        return todo.count
    }

    // MARK: statistics and settings

    static func count(_ q: Query) async throws -> Int {
        let r = try await q.count.getAggregation(source: .server)
        return r.count.intValue
    }

    static func loadPackages(_ q: Query) async throws -> [Package] {
        let r = try await q.getDocuments()
        return r.documents.map { Package(id: $0.documentID, data: $0.data()) }
    }

    static func saveSettings(_ s: AppSettings) async throws {
        let m: [String: Any] = ["pricePerKg": s.pricePerKg, "whatsapp": s.whatsapp, "holdDays": s.holdDays]
        try await settingsDoc.setData(m, merge: true)
    }

    // MARK: ads

    /// Saves an ad. A new picture/video goes to Firebase Storage first; the
    /// file it replaces (or a removed one) is deleted afterwards.
    static func saveAd(_ old: Ad?, fields: [String: Any], upload: AdUpload?, removeMedia: Bool) async throws {
        let ref = old.map { ads.document($0.id) } ?? ads.document()
        var m = fields
        if let upload {
            let path = "ads/\(ref.documentID)/\(Int(Date().timeIntervalSince1970 * 1000)).\(upload.ext)"
            let file = Storage.storage().reference(withPath: path)
            let meta = StorageMetadata()
            meta.contentType = upload.contentType
            _ = try await file.putDataAsync(upload.data, metadata: meta)
            m["media"] = try await file.downloadURL().absoluteString
            m["mediaType"] = upload.isVideo ? "video" : "image"
            m["mediaPath"] = path
        } else if removeMedia || old == nil {
            m["media"] = ""
            m["mediaType"] = ""
            m["mediaPath"] = ""
        }
        if old == nil {
            m["active"] = true
            m["createdAt"] = FieldValue.serverTimestamp()
        }
        try await ref.setData(m, merge: true)
        if upload != nil || removeMedia { await deleteFile(old?.mediaPath ?? "") }
    }

    static func setAdActive(_ ad: Ad, _ on: Bool) async throws {
        try await ads.document(ad.id).updateData(["active": on])
    }

    static func deleteAd(_ ad: Ad) async throws {
        try await ads.document(ad.id).delete()
        await deleteFile(ad.mediaPath)
    }

    private static func deleteFile(_ path: String) async {
        guard !path.isEmpty else { return }
        try? await Storage.storage().reference(withPath: path).delete() // already gone: fine
    }
}

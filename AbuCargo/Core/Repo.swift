import FirebaseAuth
import FirebaseFirestore
import Foundation

enum RepoError: LocalizedError {
    case noFreeCode(String)
    case notSignedIn
    var errorDescription: String? {
        switch self {
        case .noFreeCode(let b): return "No free client code for \(b)"
        case .notSignedIn: return "Not signed in"
        }
    }
}

/// Firestore reads/writes of the client app. Same documents and rules as the
/// Android app (app/lib/core/repo.dart, app/firestore.rules).
enum Repo {
    static var db: Firestore { Firestore.firestore() }
    static var users: CollectionReference { db.collection("users") }
    static var codes: CollectionReference { db.collection("codes") }
    static var tracks: CollectionReference { db.collection("tracks") }
    static var packages: CollectionReference { db.collection("packages") }
    static var ads: CollectionReference { db.collection("ads") }
    static var settingsDoc: DocumentReference { db.collection("settings").document("app") }

    static func uid() throws -> String {
        guard let u = Auth.auth().currentUser?.uid else { throw RepoError.notSignedIn }
        return u
    }

    // MARK: profile

    /// Creates the client profile. The client code (ABU4433) is reserved by a
    /// `codes/{code}` document in the same transaction; on a clash the next
    /// free one is taken (ABU4433-2 …).
    @discardableResult
    static func createProfile(name: String, phone: String, lang: String) async throws -> String {
        guard let u = Auth.auth().currentUser else { throw RepoError.notSignedIn }
        let base = baseClientCode(name: name, phone: phone)
        let result = try await db.runTransaction { tx, errorPointer -> Any? in
            do {
                let me = try tx.getDocument(users.document(u.uid))
                if me.exists { return me.data()?["code"] as? String }
                var code: String?
                for c in codeCandidates(base) {
                    let taken = try tx.getDocument(codes.document(c))
                    if !taken.exists || taken.data()?["uid"] as? String == u.uid {
                        code = c
                        break
                    }
                }
                guard let code else { throw RepoError.noFreeCode(base) }
                tx.setData(["uid": u.uid], forDocument: codes.document(code))
                tx.setData([
                    "code": code,
                    "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
                    "phone": phone.trimmingCharacters(in: .whitespacesAndNewlines),
                    "email": u.email ?? "",
                    "lang": lang,
                    "role": "client",
                    "fcmTokens": [String](),
                    "createdAt": FieldValue.serverTimestamp(),
                ], forDocument: users.document(u.uid))
                return code
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        return result as? String ?? ""
    }

    static func updateLang(_ lang: String) async {
        guard let uid = try? uid() else { return }
        try? await users.document(uid).updateData(["lang": lang])
    }

    static func addFcmToken(_ token: String) async {
        guard let uid = try? uid() else { return }
        try? await users.document(uid).updateData(["fcmTokens": FieldValue.arrayUnion([token])])
    }

    /// Removes the profile and the reserved client code. Parcel history stays
    /// for the company's records (as the privacy policy says).
    static func deleteProfileData(_ me: AppUser) async throws {
        let b = db.batch()
        b.deleteDocument(users.document(me.uid))
        if !me.code.isEmpty && !me.code.hasPrefix("AB-") { b.deleteDocument(codes.document(me.code)) }
        try await b.commit()
    }

    // MARK: tracks

    static func addTrack(_ raw: String, me: AppUser) async throws -> AddTrackResult {
        let code = normalizeTrack(raw)
        guard isValidTrack(code) else { return .invalid }
        let ref = tracks.document(code)
        do {
            return try await addTrackTx(ref, me: me)
        } catch let e as NSError where e.domain == FirestoreErrorDomain
            && e.code == FirestoreErrorCode.permissionDenied.rawValue {
            // The rules hide tracks that belong to another client.
            return .ownedByOther
        }
    }

    private static func addTrackTx(_ ref: DocumentReference, me: AppUser) async throws -> AddTrackResult {
        let r = try await db.runTransaction { tx, errorPointer -> Any? in
            do {
                let d = try tx.getDocument(ref)
                var owner: [String: Any] = [
                    "owner": me.uid,
                    "ownerCode": me.code,
                    "ownerName": me.name,
                    "updatedAt": FieldValue.serverTimestamp(),
                ]
                if !d.exists {
                    owner["status"] = TrackStatus.registered.rawValue
                    owner["pieces"] = 1
                    owner["createdAt"] = FieldValue.serverTimestamp()
                    tx.setData(owner, forDocument: ref)
                    return "added"
                }
                let cur = d.data()?["owner"] as? String
                if cur == me.uid { return "mine" }
                if cur != nil { return "other" }
                tx.updateData(owner, forDocument: ref)
                return "claimed"
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
        }
        switch r as? String {
        case "added": return .added
        case "claimed": return .claimed
        case "mine": return .alreadyMine
        default: return .ownedByOther
        }
    }

    static func deleteMyTrack(_ code: String) async throws {
        try await tracks.document(code).delete()
    }
}

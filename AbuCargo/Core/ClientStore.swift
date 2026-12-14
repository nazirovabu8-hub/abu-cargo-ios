import FirebaseFirestore
import Foundation

/// Live data of the signed-in client: tracks, packages, settings, ads.
@MainActor
final class ClientStore: ObservableObject {
    @Published private(set) var tracks: [Track]?
    @Published private(set) var packages: [String: Package] = [:]
    @Published private(set) var settings = AppSettings()
    @Published private(set) var ads: [Ad] = []
    @Published private(set) var error: String?
    /// Open tab of the main screen (kept when the language changes).
    @Published var tab = 0
    /// Staff can switch to the client's screens and back.
    @Published var clientView = false

    private var listeners: [ListenerRegistration] = []

    func start(uid: String) {
        stop()
        listeners.append(Repo.tracks.whereField("owner", isEqualTo: uid).addSnapshotListener { [weak self] s, e in
            Task { @MainActor in
                guard let self else { return }
                if let e { self.error = e.localizedDescription; return }
                let list = (s?.documents ?? []).map { Track(code: $0.documentID, data: $0.data()) }
                self.tracks = list.sorted {
                    ($0.updatedAt ?? $0.createdAt ?? .distantPast) > ($1.updatedAt ?? $1.createdAt ?? .distantPast)
                }
                self.error = nil
            }
        })
        listeners.append(Repo.packages.whereField("owner", isEqualTo: uid).addSnapshotListener { [weak self] s, _ in
            Task { @MainActor in
                guard let self, let s else { return }
                self.packages = Dictionary(uniqueKeysWithValues: s.documents.map {
                    ($0.documentID, Package(id: $0.documentID, data: $0.data()))
                })
            }
        })
        listeners.append(Repo.settingsDoc.addSnapshotListener { [weak self] s, _ in
            Task { @MainActor in self?.settings = AppSettings(data: s?.data()) }
        })
        listeners.append(Repo.ads.whereField("active", isEqualTo: true).addSnapshotListener { [weak self] s, _ in
            Task { @MainActor in
                guard let self, let s else { return }
                // oldest first, so the rotation order stays the same
                self.ads = s.documents.map { Ad(id: $0.documentID, data: $0.data()) }
                    .sorted { ($0.createdAt ?? .distantFuture) < ($1.createdAt ?? .distantFuture) }
                MediaCache.shared.clean(keeping: self.ads.map(\.media))
            }
        })
    }

    func stop() {
        listeners.forEach { $0.remove() }
        listeners = []
    }

    /// Active parcels first (newest on top), then finished ones.
    var sortedTracks: [Track] {
        let list = tracks ?? []
        return list.filter { $0.status < .issued } + list.filter { $0.status >= .issued }
    }

    var activeCount: Int { (tracks ?? []).filter { $0.status < .issued }.count }
}

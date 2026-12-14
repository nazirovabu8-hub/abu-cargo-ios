import FirebaseFirestore
import Foundation

/// Live list of Firestore documents for one screen. `items` is nil while loading.
@MainActor
final class LiveQuery<T>: ObservableObject {
    @Published private(set) var items: [T]?
    @Published private(set) var error: String?
    private var listener: ListenerRegistration?
    private var key = ""

    /// Starts listening. Calling it again with the same `key` changes nothing.
    func listen(_ query: Query, key newKey: String = "", map: @escaping (String, [String: Any]) -> T) {
        guard newKey != key || listener == nil else { return }
        listener?.remove()
        key = newKey
        items = nil
        error = nil
        listener = query.addSnapshotListener { [weak self] s, e in
            Task { @MainActor in
                guard let self, self.key == newKey else { return }
                if let e {
                    self.error = e.localizedDescription
                    return
                }
                self.items = (s?.documents ?? []).map { map($0.documentID, $0.data()) }
                self.error = nil
            }
        }
    }

    deinit { listener?.remove() }
}

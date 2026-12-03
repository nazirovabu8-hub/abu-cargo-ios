import CryptoKit
import Foundation

/// Keeps ad pictures and videos on the phone, so each file is downloaded once
/// (Firebase Storage traffic is limited on the free plan).
actor MediaCache {
    static let shared = MediaCache()

    nonisolated let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ads", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()
    private var running: [String: Task<URL, Error>] = [:]

    nonisolated func fileName(_ url: String) -> String {
        let hash = SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined().prefix(32)
        let path = URL(string: url)?.path ?? ""
        let ext = (path as NSString).pathExtension.lowercased()
        return ext.isEmpty || ext.count > 5 ? String(hash) : "\(hash).\(ext)"
    }

    /// Local copy of the file, downloading it first if needed.
    func file(for url: String) async throws -> URL {
        let local = dir.appendingPathComponent(fileName(url))
        if FileManager.default.fileExists(atPath: local.path) { return local }
        if let t = running[url] { return try await t.value }
        let task = Task<URL, Error> {
            guard let remote = URL(string: url) else { throw URLError(.badURL) }
            let (tmp, resp) = try await URLSession.shared.download(from: remote)
            if let h = resp as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
                throw URLError(.badServerResponse)
            }
            try? FileManager.default.removeItem(at: local)
            try FileManager.default.moveItem(at: tmp, to: local)
            return local
        }
        running[url] = task
        defer { running[url] = nil }
        return try await task.value
    }

    /// Removes files of ads that are no longer shown.
    nonisolated func clean(keeping urls: [String]) {
        let keep = Set(urls.filter { !$0.isEmpty }.map(fileName))
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        for f in files where !keep.contains(f) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(f))
        }
    }
}

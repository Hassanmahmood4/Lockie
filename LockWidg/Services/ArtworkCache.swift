import CryptoKit
import Foundation

/// Album artwork on disk in the Caches folder, downloaded once per URL and
/// trimmed to a size limit, oldest first.
actor ArtworkCache {
    static let defaultLimit = 50 * 1024 * 1024

    private let directory: URL
    private let limit: Int
    private let session: URLSession

    init(
        directory: URL = URL.cachesDirectory.appending(path: "io.github.hassanmahmood4.lockwidg/Artwork"),
        limit: Int = ArtworkCache.defaultLimit,
        session: URLSession = .shared
    ) {
        self.directory = directory
        self.limit = limit
        self.session = session
    }

    /// Cached data, or nil if the download fails.
    func data(for url: URL) async -> Data? {
        let file = fileURL(for: url)
        if let data = try? Data(contentsOf: file) {
            // Mark as recently used, so trimming keeps it.
            try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
            return data
        }
        guard let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        store(data, for: url)
        return data
    }

    func store(_ data: Data, for url: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(for: url), options: .atomic)
        trim()
    }

    /// Deletes the least recently used files until the folder fits the limit.
    func trim() {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys
        ) else { return }

        var entries = files.compactMap { file -> (url: URL, size: Int, date: Date)? in
            guard let values = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = entries.reduce(0) { $0 + $1.size }
        guard total > limit else { return }

        entries.sort { $0.date < $1.date }
        for entry in entries where total > limit {
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    func totalSize() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.fileSizeKey]
        )) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private func fileURL(for url: URL) -> URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = hash.map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name)
    }
}

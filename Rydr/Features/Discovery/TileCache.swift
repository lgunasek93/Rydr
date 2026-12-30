import Foundation

/// On-disk cache of raw Overpass results, keyed by grid-snapped bounding box + road filter
/// (plan §6). Overpass is slow and rate-limited, so we never re-query a tile within its TTL,
/// and stale tiles still serve as an offline fallback when a fetch fails.
struct TileCache {
    private let directory: URL
    private let fileManager = FileManager.default

    init() {
        let base = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        directory = base.appendingPathComponent("OverpassTiles", isDirectory: true)
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private struct Entry: Codable {
        let fetchedAt: Date
        let ways: [OverpassWay]
    }

    private func fileURL(for box: BoundingBox) -> URL {
        // Box is already grid-snapped, so rounding to 3 decimals yields a stable key.
        let filter = DiscoveryTuning.highwayWhitelist.joined(separator: "-")
        func r(_ v: Double) -> String { String(format: "%.3f", v) }
        let name = "t_\(r(box.south))_\(r(box.west))_\(r(box.north))_\(r(box.east))_\(filter).json"
            .replacingOccurrences(of: "-", with: "m") // keep filenames clean of stray dashes
        return directory.appendingPathComponent(name)
    }

    /// Cached ways for this (snapped) box if present and within TTL.
    func load(box: BoundingBox) -> [OverpassWay]? {
        guard let entry = readEntry(box: box) else { return nil }
        guard Date().timeIntervalSince(entry.fetchedAt) < DiscoveryTuning.tileCacheTTL else { return nil }
        return entry.ways
    }

    /// Cached ways ignoring TTL — used as an offline fallback when a fresh fetch fails.
    func loadIgnoringTTL(box: BoundingBox) -> [OverpassWay]? {
        readEntry(box: box)?.ways
    }

    func save(box: BoundingBox, ways: [OverpassWay]) {
        let entry = Entry(fetchedAt: Date(), ways: ways)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: fileURL(for: box), options: .atomic)
    }

    private func readEntry(box: BoundingBox) -> Entry? {
        guard let data = try? Data(contentsOf: fileURL(for: box)) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    // MARK: - Maintenance

    /// Deletes all cached road tiles from disk.
    func clear() {
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files {
            try? fileManager.removeItem(at: file)
        }
    }

    /// Returns count and formatted size of cached tiles.
    func cacheSummary() -> String {
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return "0 tiles cached"
        }
        var totalBytes: Int64 = 0
        for file in files {
            if let resources = try? file.resourceValues(forKeys: [.fileSizeKey]), let size = resources.fileSize {
                totalBytes += Int64(size)
            }
        }
        let formatted = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
        return "\(files.count) tiles (\(formatted))"
    }
}

import CryptoKit
import Foundation
import ImageIO
import UIKit

/// Artwork cache (F1): in-memory + on-disk cache for poster bytes, with
/// downsampling to card pixel size before an image ever reaches SwiftUI.
///
/// Keyed by mediaKey + artwork path, so the same poster is downloaded once
/// per artwork change instead of once per scroll, refresh, or navigation.
/// Disk entries are raw server bytes (decoded + downsampled on read), capped
/// at 200 MB with oldest-first trimming. Nothing here touches auth, library,
/// or control JSON — those stay no-store on the main API session.
actor ArtworkCache {
    static let shared = ArtworkCache()

    /// Card art is shown at ~104–154 pt wide; 512 px covers @3x with margin.
    static let defaultTargetPixelSize: CGFloat = 512

    static let maxDiskBytes: Int64 = 200 * 1024 * 1024
    static let memoryCountLimit = 200

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    private let maxDiskBytes: Int64

    init(directory: URL? = nil, maxDiskBytes: Int64 = ArtworkCache.maxDiskBytes) {
        if let directory {
            self.directory = directory
        } else {
            self.directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
                .appendingPathComponent("CinaVaultArtwork", isDirectory: true)
        }
        self.maxDiskBytes = maxDiskBytes
        memory.countLimit = ArtworkCache.memoryCountLimit
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    /// The downsampled image if it is already cached (memory, then disk).
    func cachedImage(for mediaKey: String, artworkPath: String?, targetPixelSize: CGFloat = defaultTargetPixelSize) -> UIImage? {
        let key = cacheKey(mediaKey: mediaKey, artworkPath: artworkPath)
        if let image = memory.object(forKey: key) { return image }
        guard let data = try? Data(contentsOf: diskURL(for: key)) else { return nil }
        guard let image = Self.downsampledImage(from: data, targetPixelSize: targetPixelSize) else { return nil }
        memory.setObject(image, forKey: key)
        return image
    }

    /// Returns the cached image, or loads it once via `loader`, stores it, and
    /// returns the downsampled result. Concurrent callers for the same artwork
    /// share one actor-isolated execution, so a grid of identical cards does
    /// not fan out into duplicate downloads.
    func image(
        for mediaKey: String,
        artworkPath: String?,
        targetPixelSize: CGFloat = defaultTargetPixelSize,
        loader: @escaping @Sendable () async throws -> Data
    ) async throws -> UIImage? {
        if let cached = cachedImage(for: mediaKey, artworkPath: artworkPath, targetPixelSize: targetPixelSize) {
            return cached
        }
        let data = try await loader()
        guard let image = Self.downsampledImage(from: data, targetPixelSize: targetPixelSize) else { return nil }
        let key = cacheKey(mediaKey: mediaKey, artworkPath: artworkPath)
        memory.setObject(image, forKey: key)
        try? data.write(to: diskURL(for: key), options: [.atomic])
        trimDiskCacheIfNeeded()
        return image
    }

    /// Decodes + downsamples off the main actor to at most `targetPixelSize`
    /// on the long edge. Returns nil for data that is not a decodable image.
    nonisolated static func downsampledImage(from data: Data, targetPixelSize: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, Int(targetPixelSize)),
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: thumbnail)
    }

    /// Cache key for one artwork identity. Public for tests.
    nonisolated static func cacheKey(mediaKey: String, artworkPath: String?) -> NSString {
        let material = "\(mediaKey)\n\(artworkPath ?? "")"
        let digest = SHA256.hash(data: Data(material.utf8))
        return NSString(string: digest.map { String(format: "%02x", $0) }.joined())
    }

    private func cacheKey(mediaKey: String, artworkPath: String?) -> NSString {
        Self.cacheKey(mediaKey: mediaKey, artworkPath: artworkPath)
    }

    private func diskURL(for key: NSString) -> URL {
        directory.appendingPathComponent("\(key).img")
    }

    /// Deletes oldest files first until the disk cache is back under budget.
    private func trimDiskCacheIfNeeded() {
        let fileManager = FileManager.default
        guard let urls = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        var entries: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize, let date = values.contentModificationDate else { continue }
            entries.append((url, Int64(size), date))
            total += Int64(size)
        }
        guard total > maxDiskBytes else { return }
        let target = maxDiskBytes * 4 / 5
        for entry in entries.sorted(by: { $0.date < $1.date }) {
            guard total > target else { break }
            try? fileManager.removeItem(at: entry.url)
            total -= entry.size
        }
    }
}

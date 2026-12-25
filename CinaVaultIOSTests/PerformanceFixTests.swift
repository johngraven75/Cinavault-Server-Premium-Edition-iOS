import UIKit
import XCTest
@testable import CinaVaultIOS

/// Tests for the performance review fixes (F1–F6, F8): artwork-cache hits
/// and per-item revision diffs, the cached search haystack, refresh
/// coalescing and no-change no-assign, grant-cache expiry, and the
/// foreground-refresh staleness helper.
@MainActor
final class PerformanceFixTests: XCTestCase {
    private static let onePixelPNGBase64 =
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="

    private static var onePixelPNG: Data { Data(base64Encoded: onePixelPNGBase64)! }

    private func item(
        key: String,
        title: String = "Test Title",
        genre: String? = "Sci-Fi",
        artwork: String? = "/api/artwork/key",
        verified: Bool = true,
        favorite: Bool = false,
        dateAdded: String = "2026-01-01T00:00:00Z"
    ) -> MediaItem {
        MediaItem(
            mediaKey: key,
            title: title,
            mediaType: "movie",
            year: 2024,
            rating: nil,
            overview: nil,
            genre: genre,
            duration: nil,
            fileSize: nil,
            resolution: "1080p",
            codec: "h264",
            verified: verified,
            watched: false,
            favorite: favorite,
            dateAdded: dateAdded,
            lastPlayed: nil,
            tmdbId: nil,
            imdbId: nil,
            artworkUrl: artwork,
            streamUrl: "/api/stream/\(key)"
        )
    }

    private func serverInfo() -> ServerInfo {
        ServerInfo(
            name: "Test",
            product: "CinaVault",
            version: "1.0.3",
            build: "103",
            accountEmail: "test@example.com",
            permissions: [],
            remoteTransport: "HTTPS relay",
            mediaIdentifiers: "opaque",
            localPathsExposed: false
        )
    }

    private func session() -> RemoteSession {
        RemoteSession(
            endpoint: URL(string: "https://example.com")!,
            token: "test-token",
            email: "test@example.com",
            expiresAt: "2030-01-01T00:00:00Z",
            permissions: []
        )
    }

    private func payload(library: [MediaItem]) -> RefreshPayload {
        RefreshPayload(
            serverInfo: serverInfo(),
            library: library,
            controls: .unavailable("Test controls pending")
        )
    }

    private final class CallCounter: @unchecked Sendable {
        var count = 0
    }

    private func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cinavault-artwork-test-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    // MARK: - F1: artwork cache

    func testArtworkCacheHitsMemoryOnSecondLoad() async throws {
        let cache = ArtworkCache(directory: temporaryDirectory())
        let loads = CallCounter()
        let png = Self.onePixelPNG
        let first = try await cache.image(for: "key-1", artworkPath: "/api/artwork/key-1") {
            loads.count += 1
            return png
        }
        let second = try await cache.image(for: "key-1", artworkPath: "/api/artwork/key-1") {
            loads.count += 1
            return png
        }
        XCTAssertNotNil(first)
        XCTAssertNotNil(second)
        XCTAssertEqual(loads.count, 1, "Second load for the same artwork must be a cache hit")
    }

    func testArtworkCacheSurvivesAcrossInstancesViaDisk() async throws {
        let directory = temporaryDirectory()
        let firstCache = ArtworkCache(directory: directory)
        let loads = CallCounter()
        let png = Self.onePixelPNG
        _ = try await firstCache.image(for: "key-1", artworkPath: "/api/artwork/key-1") {
            loads.count += 1
            return png
        }
        XCTAssertEqual(loads.count, 1)

        let secondCache = ArtworkCache(directory: directory)
        let image = try await secondCache.image(for: "key-1", artworkPath: "/api/artwork/key-1") {
            loads.count += 1
            return png
        }
        XCTAssertNotNil(image)
        XCTAssertEqual(loads.count, 1, "A fresh cache over the same directory must hit disk, not the loader")
    }

    func testArtworkCacheKeysDifferPerArtwork() async throws {
        let cache = ArtworkCache(directory: temporaryDirectory())
        let loads = CallCounter()
        let png = Self.onePixelPNG
        for key in ["key-1", "key-2"] {
            _ = try await cache.image(for: key, artworkPath: "/api/artwork/\(key)") {
                loads.count += 1
                return png
            }
        }
        XCTAssertEqual(loads.count, 2)
    }

    func testDownsamplingRejectsNonImageData() {
        XCTAssertNil(ArtworkCache.downsampledImage(from: Data("not an image".utf8), targetPixelSize: 512))
        let image = ArtworkCache.downsampledImage(from: Self.onePixelPNG, targetPixelSize: 512)
        XCTAssertNotNil(image)
        XCTAssertLessThanOrEqual(image?.size.width ?? .infinity, 512)
    }

    // MARK: - F1: per-item artwork revision diff

    func testNoChangeRefreshBumpsNoArtworkRevision() async {
        let model = CinaVaultModel()
        model.setSessionForTesting(session())
        let items = [item(key: "a"), item(key: "b", title: "Second")]
        let firstPayload = payload(library: items)
        model.refreshDataProvider = { firstPayload }
        await model.refresh()
        let revisionAfterFirst = model.artworkRefreshRevision
        XCTAssertGreaterThan(revisionAfterFirst, 0, "First load must establish artwork revisions")
        XCTAssertEqual(model.artworkRevision(for: items[0]), 1)
        XCTAssertEqual(model.artworkRevision(for: items[1]), 1)

        await model.refresh()
        XCTAssertEqual(model.artworkRefreshRevision, revisionAfterFirst)
        XCTAssertEqual(model.artworkRevision(for: items[0]), 1)
        XCTAssertEqual(model.artworkRevision(for: items[1]), 1)
    }

    func testOnlyChangedArtworkBumpsItsRevision() async {
        let model = CinaVaultModel()
        model.setSessionForTesting(session())
        let before = [item(key: "a"), item(key: "b", title: "Second")]
        let after = [
            item(key: "a"),
            item(key: "b", title: "Second", artwork: "/api/artwork/key-b-v2"),
        ]
        let firstPayload = payload(library: before)
        model.refreshDataProvider = { firstPayload }
        await model.refresh()
        let secondPayload = payload(library: after)
        model.refreshDataProvider = { secondPayload }
        await model.refresh()
        XCTAssertEqual(model.artworkRevision(for: after[0]), 1, "Unchanged artwork must keep its revision")
        XCTAssertEqual(model.artworkRevision(for: after[1]), 2, "Changed artwork must bump only its own revision")
    }

    // MARK: - F2: cached search haystack + sort keys

    func testSearchUsesCachedHaystacks() {
        let model = CinaVaultModel()
        var items: [MediaItem] = []
        for index in 0 ..< 2_000 {
            items.append(item(key: "key-\(index)", title: "Film \(index)", genre: index.isMultiple(of: 2) ? "Sci-Fi" : "Drama"))
        }
        model.setLibraryForTesting(items)
        XCTAssertEqual(model.cachedSearchHaystack(for: items[0]), "film 0 movie 2024 sci-fi 1080p h264")
        model.setSearchQueryForTesting("sci-fi")
        XCTAssertEqual(model.filteredLibrary.count, 1_000)
        model.setSearchQueryForTesting("film 1999")
        XCTAssertEqual(model.filteredLibrary.count, 1)
        model.setSearchQueryForTesting("")
        XCTAssertEqual(model.filteredLibrary.count, 2_000)
    }

    func testSmartSortUsesCachedKeysAndKeepsFavoritesFirst() {
        let model = CinaVaultModel()
        let items = [
            item(key: "a", title: "Zulu"),
            item(key: "b", title: "Alpha", favorite: true),
            item(key: "c", title: "Mango"),
        ]
        model.setLibraryForTesting(items)
        model.setAutopilotEnabled(true)
        XCTAssertEqual(model.library.map(\.mediaKey), ["b", "c", "a"])
    }

    // MARK: - F3: refresh coalescing + no-change no-assign

    func testConcurrentRefreshesCoalesceIntoOneFetch() async {
        let model = CinaVaultModel()
        model.setSessionForTesting(session())
        let fetches = CallCounter()
        let items = [item(key: "a")]
        let expected = payload(library: items)
        model.refreshDataProvider = {
            fetches.count += 1
            try await Task.sleep(for: .milliseconds(200))
            return expected
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await model.refresh() }
            group.addTask { await model.refresh() }
            group.addTask { await model.refresh() }
        }
        XCTAssertEqual(fetches.count, 1, "Three concurrent refreshes must share one fetch")
        XCTAssertEqual(model.library.count, 1)
    }

    func testNoChangeRefreshAssignsNothingNew() async {
        let model = CinaVaultModel()
        model.setSessionForTesting(session())
        let items = [item(key: "a"), item(key: "b", title: "Second")]
        let expected = payload(library: items)
        model.refreshDataProvider = { expected }
        await model.refresh()
        let firstLibrary = model.library
        let firstRevision = model.artworkRefreshRevision
        await model.refresh()
        XCTAssertEqual(model.library, firstLibrary)
        XCTAssertEqual(model.artworkRefreshRevision, firstRevision)
    }

    // MARK: - F4: foreground refresh staleness

    func testRefreshIfStaleOnlyRefreshesWhenStale() async {
        let model = CinaVaultModel()
        model.setSessionForTesting(session())
        let fetches = CallCounter()
        let expected = payload(library: [item(key: "a")])
        model.refreshDataProvider = {
            fetches.count += 1
            return expected
        }
        // No refresh yet: stale, so it fetches.
        await model.refreshIfStale()
        XCTAssertEqual(fetches.count, 1)
        // Just refreshed: fresh, so it must not fetch again.
        await model.refreshIfStale()
        XCTAssertEqual(fetches.count, 1)
        // 120 s ago: stale again.
        model.setLastRefreshDateForTesting(Date().addingTimeInterval(-120))
        await model.refreshIfStale()
        XCTAssertEqual(fetches.count, 2)
    }

    func testIsRefreshStaleNeedsSessionAndAge() {
        let model = CinaVaultModel()
        XCTAssertFalse(model.isRefreshStale(), "No session means no foreground refresh")
        model.setSessionForTesting(session())
        XCTAssertTrue(model.isRefreshStale(), "No refresh yet means stale")
        model.setLastRefreshDateForTesting(Date())
        XCTAssertFalse(model.isRefreshStale())
        XCTAssertTrue(model.isRefreshStale(maxAge: 60, now: Date().addingTimeInterval(61)))
        XCTAssertFalse(model.isRefreshStale(maxAge: 60, now: Date().addingTimeInterval(59)))
    }

    // MARK: - F6/F7: grant-cache expiry

    func testGrantCacheReusesUnexpiredGrant() {
        var cache = CastGrantCache()
        let grant = CastGrant(
            streamUrl: "https://example.com/stream",
            artworkUrl: nil,
            expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(3_600))
        )
        cache.store(grant, for: "key-1")
        XCTAssertEqual(cache.grant(for: "key-1"), grant)
    }

    func testGrantCacheRejectsExpiredAndNearExpiryGrants() {
        var cache = CastGrantCache()
        let expired = CastGrant(
            streamUrl: "https://example.com/stream",
            artworkUrl: nil,
            expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))
        )
        cache.store(expired, for: "key-1")
        XCTAssertNil(cache.grant(for: "key-1"), "An expired grant must never be reused")
        XCTAssertFalse(CastGrantCache.isValid(expired))

        let nearExpiry = CastGrant(
            streamUrl: "https://example.com/stream",
            artworkUrl: nil,
            expiresAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(30))
        )
        cache.store(nearExpiry, for: "key-2")
        XCTAssertNil(
            cache.grant(for: "key-2"),
            "A grant expiring inside the 60 s safety margin must never be reused"
        )
    }

    func testGrantCacheRejectsUnparseableExpiry() {
        var cache = CastGrantCache()
        let broken = CastGrant(streamUrl: "https://example.com/stream", artworkUrl: nil, expiresAt: "soon")
        cache.store(broken, for: "key-1")
        XCTAssertNil(cache.grant(for: "key-1"))
        XCTAssertNil(CastGrantCache.expiryDate(of: broken))
    }

    func testGrantCacheParsesFractionalSecondExpiry() {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let grant = CastGrant(
            streamUrl: "https://example.com/stream",
            artworkUrl: nil,
            expiresAt: formatter.string(from: Date().addingTimeInterval(3_600))
        )
        XCTAssertTrue(CastGrantCache.isValid(grant))
    }

    // MARK: - F5: pose-change tolerance

    func testPoseIsCloseWithinTolerance() {
        let base = PortraitPose(yaw: 0.1, pitch: 0.02, roll: 0, blink: 0.5, brow: 0.1, mouth: 0.3)
        XCTAssertTrue(base.isClose(to: PortraitPose(yaw: 0.101, pitch: 0.021, roll: 0.001, blink: 0.501, brow: 0.101, mouth: 0.301)))
        XCTAssertFalse(base.isClose(to: PortraitPose(yaw: 0.2, pitch: 0.02, roll: 0, blink: 0.5, brow: 0.1, mouth: 0.3)))
        XCTAssertFalse(base.isClose(to: PortraitPose(yaw: 0.1, pitch: 0.02, roll: 0, blink: 0.0, brow: 0.1, mouth: 0.3)))
    }

    // MARK: - F8: memoized library counts

    func testLibraryCountsAreMemoizedOnAssignment() {
        let model = CinaVaultModel()
        let items = [
            item(key: "a", artwork: nil, verified: false, favorite: true),
            item(key: "b", artwork: "", verified: true, favorite: false),
            item(key: "c", artwork: "/api/artwork/c", verified: true, favorite: true),
        ]
        model.setLibraryForTesting(items)
        XCTAssertEqual(model.libraryCounts.missingArtwork, 1)
        XCTAssertEqual(model.libraryCounts.missingArtworkOrEmpty, 2)
        XCTAssertEqual(model.libraryCounts.unverified, 1)
        XCTAssertEqual(model.libraryCounts.favorites, 2)
        model.setLibraryForTesting([])
        XCTAssertEqual(model.libraryCounts, LibraryCounts())
    }
}

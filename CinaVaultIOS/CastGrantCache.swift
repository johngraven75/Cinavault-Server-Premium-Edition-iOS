import Foundation

/// Cast-grant cache (F6c/F7a): one grant per mediaKey, reused while its
/// server `expiresAt` is still in the future. The Player and the Casting
/// Center both go through `CinaVaultModel.createCastGrant`, so a
/// play-then-cast flow now buys one grant instead of two.
///
/// A grant whose expiry cannot be parsed, or which expires within the
/// safety margin, is never reused — the caller buys a fresh one instead.
struct CastGrantCache {
    /// Grants expiring sooner than this are treated as already expired, so
    /// playback/casting never starts on a grant that dies mid-handshake.
    static let expirySafetyMargin: TimeInterval = 60

    private var grants: [String: CastGrant] = [:]

    /// The cached grant for `mediaKey` when it is still valid at `now`.
    func grant(for mediaKey: String, now: Date = Date()) -> CastGrant? {
        guard let grant = grants[mediaKey], Self.isValid(grant, now: now) else { return nil }
        return grant
    }

    mutating func store(_ grant: CastGrant, for mediaKey: String) {
        grants[mediaKey] = grant
    }

    mutating func invalidate(for mediaKey: String) {
        grants.removeValue(forKey: mediaKey)
    }

    mutating func invalidateAll() {
        grants.removeAll()
    }

    /// A grant is valid only when `expiresAt` parses as ISO-8601 and lies
    /// beyond `now` plus the safety margin.
    static func isValid(_ grant: CastGrant, now: Date = Date()) -> Bool {
        guard let expiry = Self.expiryDate(of: grant) else { return false }
        return expiry.timeIntervalSince(now) > expirySafetyMargin
    }

    /// Parses the server's ISO-8601 `expiresAt`, with and without fractional
    /// seconds. Returns nil when the value is not a parseable date.
    static func expiryDate(of grant: CastGrant) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: grant.expiresAt) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: grant.expiresAt)
    }
}

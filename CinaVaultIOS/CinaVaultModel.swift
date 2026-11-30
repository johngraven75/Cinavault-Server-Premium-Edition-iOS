import Foundation
import SwiftUI

struct ClientPreferences: Codable, Equatable {
    var motionEnabled = true
    var denseGridEnabled = true
    var aiAutopilotEnabled = true
    var automaticRefreshEnabled = true
    var preferAirPlay = true
}

struct ArtworkRequestIdentity: Hashable {
    let mediaKey: String
    let artworkPath: String?
    let refreshRevision: UInt64
}

/// Memoized per-library counts (F8), recomputed only when the library
/// changes, instead of three O(n) filters on every body evaluation.
struct LibraryCounts: Equatable {
    var missingArtwork = 0
    var missingArtworkOrEmpty = 0
    var unverified = 0
    var favorites = 0
}

/// One refresh payload, so tests can drive `refresh()` without a server.
struct RefreshPayload {
    let serverInfo: ServerInfo
    let library: [MediaItem]
    let controls: ControlSnapshot
}

@MainActor
final class CinaVaultModel: ObservableObject {
    @Published private(set) var session: RemoteSession?
    @Published private(set) var serverInfo: ServerInfo?
    @Published private(set) var library: [MediaItem] = []
    @Published private(set) var controlSnapshot = ControlSnapshot.unavailable(
        "The server has not synchronized mobile controls yet."
    )

    // SwiftUI's global @ViewBuilder router is evaluated from a nonisolated helper.
    // Reads are safe because all mutations remain confined to setDestination(_:) on MainActor.
    nonisolated(unsafe) private(set) var destination: AppDestination = .library
    @Published private var navigationRevision: UInt64 = 0

    @Published var selectedMedia: MediaItem?
    @Published var searchQuery = "" {
        didSet { scheduleSearchDebounce() }
    }
    /// The query `filteredLibrary` actually filters on. It trails
    /// `searchQuery` by ~150 ms (F2 debounce): the field itself stays
    /// immediate while filtering settles after typing pauses.
    @Published private(set) var effectiveSearchQuery = ""
    @Published var loading = false
    @Published var refreshing = false
    @Published var runningControlAction: String?
    @Published var statusMessage = "Ready"
    @Published var errorMessage: String?
    @Published var commandPaletteOpen = false
    @Published var preferences: ClientPreferences
    @Published private(set) var lastRefreshDate: Date?
    @Published private(set) var artworkRefreshRevision: UInt64 = 0
    @Published private(set) var libraryCounts = LibraryCounts()
    @Published private(set) var agent = AgentState()

    private let api = CinaVaultAPI()
    private let keychain = KeychainSessionStore()
    private let preferencesKey = "cinavault_ios_preferences_v2"
    private var automaticRefreshTask: Task<Void, Never>?
    private var searchDebounceTask: Task<Void, Never>?

    // MARK: - F2: cached search + sort indexes

    /// Lowercased haystack per mediaKey, built once per library assignment.
    /// `filteredLibrary` then does one `contains` per item instead of up to
    /// six `.lowercased()` calls per item per keystroke.
    private var searchHaystacks: [String: String] = [:]
    /// Lowercased title sort key per mediaKey, so `smartSort` no longer runs
    /// `localizedCaseInsensitiveCompare` inside its comparator.
    private var titleSortKeys: [String: String] = [:]

    // MARK: - F1: per-item artwork revisions

    /// Artwork URL per mediaKey from the last refresh, and a revision counter
    /// per mediaKey that only moves when that item's artwork actually
    /// changes. Views key artwork work on the per-item revision, so a
    /// no-change refresh invalidates no posters at all.
    private var artworkURLsByMediaKey: [String: String?] = [:]
    private var artworkRevisionByMediaKey: [String: UInt64] = [:]

    // MARK: - F3: refresh coalescing

    /// The refresh currently in flight, if any. Concurrent `refresh()` calls
    /// await this one task instead of each downloading the full library.
    private var refreshTask: Task<Void, Never>?
    /// Test seam: when set, `refresh()` fetches from here instead of the
    /// network. Nil in production.
    var refreshDataProvider: (() async throws -> RefreshPayload)?

    /// True while a refresh is in flight (used by `refreshIfStale`).
    var isRefreshInFlight: Bool { refreshTask != nil }

    // MARK: - F6/F7: cast-grant cache

    /// Grants cached per mediaKey until their `expiresAt` (F6c/F7a).
    private var grantCache = CastGrantCache()

    init() {
        if let data = UserDefaults.standard.data(forKey: preferencesKey),
           let decoded = try? JSONDecoder().decode(ClientPreferences.self, from: data) {
            preferences = decoded
        } else {
            preferences = ClientPreferences()
        }

        session = keychain.load()
        if session != nil {
            loading = true
            Task { await refresh() }
        }
        configureAutomaticRefresh()
    }

    deinit {
        automaticRefreshTask?.cancel()
        searchDebounceTask?.cancel()
    }

    // MARK: - Search (F2)

    /// One lowercased haystack per item: title, type, year, genre,
    /// resolution, codec. Built once per library assignment, never per
    /// keystroke.
    static func searchHaystack(for item: MediaItem) -> String {
        [
            item.title,
            item.mediaType,
            item.year.map(String.init),
            item.genre,
            item.resolution,
            item.codec,
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()
    }

    /// The cached haystack for an item, if the indexes cover it.
    func cachedSearchHaystack(for item: MediaItem) -> String? {
        searchHaystacks[item.mediaKey]
    }

    var filteredLibrary: [MediaItem] {
        let query = effectiveSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return library }
        return library.filter { item in
            (searchHaystacks[item.mediaKey] ?? Self.searchHaystack(for: item)).contains(query)
        }
    }

    var hfTokenStatus: String {
        controlSnapshot.section(.intelligence)?.metrics.first {
            $0.label.localizedCaseInsensitiveContains("token")
        }?.value ?? "Managed by Windows secure store"
    }

    var metadataProviderStatus: String {
        controlSnapshot.section(.extensions)?.metrics.first {
            $0.label.localizedCaseInsensitiveContains("provider")
                || $0.label.localizedCaseInsensitiveContains("metadata")
        }?.value ?? "Startup readiness synchronized from Windows"
    }

    func loginWithPassword(endpoint: String, email: String, password: String) {
        authenticate(status: "Signing in securely") {
            try await self.api.loginWithPassword(endpoint: endpoint, email: email, password: password)
        }
    }

    func loginWithAccessKey(endpoint: String, accessKey: String) {
        authenticate(status: "Validating encrypted access key") {
            try await self.api.loginWithAccessKey(endpoint: endpoint, accessKey: accessKey)
        }
    }

    func logout() {
        automaticRefreshTask?.cancel()
        searchDebounceTask?.cancel()
        refreshTask?.cancel()
        refreshTask = nil
        keychain.clear()
        session = nil
        serverInfo = nil
        setLibrary([])
        artworkRefreshRevision &+= 1
        artworkURLsByMediaKey = [:]
        artworkRevisionByMediaKey = [:]
        grantCache.invalidateAll()
        controlSnapshot = .unavailable("Sign in to synchronize controls.")
        selectedMedia = nil
        agent = AgentState()
        setDestination(.library)
        statusMessage = "Signed out"
        errorMessage = nil
    }

    func navigate(_ destination: AppDestination) {
        setDestination(destination)
        commandPaletteOpen = false
        errorMessage = nil
    }

    func open(_ item: MediaItem) {
        selectedMedia = item
        setDestination(.player)
        statusMessage = "Opening \(item.title)"
    }

    // MARK: - Refresh (F3, F4)

    /// Refreshes the library, coalescing concurrent callers into the one
    /// in-flight fetch (F3). A no-change payload assigns nothing and bumps
    /// no artwork revision, so it causes no re-render and no artwork storm.
    func refresh() async {
        if let inFlight = refreshTask {
            await inFlight.value
            return
        }
        let task = Task { await performRefresh() }
        refreshTask = task
        await task.value
        refreshTask = nil
    }

    /// Refreshes only when the last successful refresh is older than
    /// `maxAge` (default 60 s), a session exists, and no refresh is already
    /// in flight (F4). Called when the app returns to the foreground, where
    /// the 5-minute timer alone left the library stale for up to 5 minutes.
    func refreshIfStale(maxAge: TimeInterval = 60) async {
        guard isRefreshStale(maxAge: maxAge) else { return }
        await refresh()
    }

    /// Staleness check behind `refreshIfStale`, factored out for tests.
    /// True when a session exists and there is no fresh-enough refresh.
    func isRefreshStale(maxAge: TimeInterval = 60, now: Date = Date()) -> Bool {
        guard session != nil, !isRefreshInFlight else { return false }
        guard let last = lastRefreshDate else { return true }
        return now.timeIntervalSince(last) >= maxAge
    }

    private func performRefresh() async {
        guard let session else { return }
        refreshing = true
        errorMessage = nil
        statusMessage = "Synchronizing encrypted library and controls"

        do {
            let payload: RefreshPayload
            if let provider = refreshDataProvider {
                payload = try await provider()
            } else {
                async let serverInfoRequest = api.loadServerInfo(session: session)
                async let libraryRequest = api.loadLibrary(session: session)
                let controlsTask = Task {
                    try? await api.loadControlSnapshot(session: session)
                }
                let (serverInfo, mediaItems) = try await (serverInfoRequest, libraryRequest)
                let controls = await controlsTask.value ?? .unavailable(
                    "The Windows server has not enabled authenticated mobile control endpoints yet."
                )
                payload = RefreshPayload(serverInfo: serverInfo, library: mediaItems, controls: controls)
            }

            // Build the search/sort indexes for the incoming items before
            // sorting, so smartSort reads cached keys (F2).
            rebuildDerivedLibraryState(for: payload.library)
            let refreshedLibrary = preferences.aiAutopilotEnabled ? smartSort(payload.library) : payload.library

            // No-change refresh: assign nothing, bump nothing (F3). The
            // library array is Equatable, so this is an exact payload diff
            // on mediaKey + artwork + all displayed fields.
            let libraryChanged = refreshedLibrary != library
            if libraryChanged {
                self.serverInfo = payload.serverInfo
                setLibrary(refreshedLibrary)
                if let selected = selectedMedia {
                    selectedMedia = refreshedLibrary.first { $0.mediaKey == selected.mediaKey } ?? selected
                }
            } else if payload.serverInfo != serverInfo {
                self.serverInfo = payload.serverInfo
            }
            bumpArtworkRevisions(for: refreshedLibrary)
            controlSnapshot = payload.controls
            refreshing = false
            loading = false
            lastRefreshDate = Date()
            statusMessage = payload.controls.available
                ? "\(library.count) encrypted media records and controls synchronized"
                : "\(library.count) encrypted media records synchronized; \(payload.controls.message)"
        } catch {
            refreshing = false
            loading = false
            errorMessage = error.localizedDescription
            statusMessage = "Remote synchronization needs attention"
        }
    }

    /// Bumps the artwork revision only for items whose artwork URL actually
    /// changed (or that are new), and the global revision alongside them
    /// (F1). A no-change refresh bumps nothing, so no poster re-downloads.
    private func bumpArtworkRevisions(for items: [MediaItem]) {
        var changed = false
        var nextURLs: [String: String?] = [:]
        nextURLs.reserveCapacity(items.count)
        for item in items {
            nextURLs[item.mediaKey] = item.artworkUrl
            if artworkURLsByMediaKey[item.mediaKey] != item.artworkUrl {
                artworkRevisionByMediaKey[item.mediaKey, default: 0] &+= 1
                changed = true
            }
        }
        // Items that disappeared take their artwork state with them.
        if Set(artworkURLsByMediaKey.keys) != Set(nextURLs.keys) { changed = true }
        artworkURLsByMediaKey = nextURLs
        if changed { artworkRefreshRevision &+= 1 }
    }

    /// The per-item artwork revision a view keys its artwork task on (F1).
    func artworkRevision(for item: MediaItem) -> UInt64 {
        artworkRevisionByMediaKey[item.mediaKey] ?? 0
    }

    func runControlAction(_ actionID: String) {
        guard let session, runningControlAction == nil, !actionID.isEmpty else { return }
        runningControlAction = actionID
        errorMessage = nil
        statusMessage = "Running secure control action"

        Task {
            do {
                statusMessage = try await api.runControlAction(session: session, actionID: actionID)
                runningControlAction = nil
                await refresh()
            } catch {
                runningControlAction = nil
                errorMessage = error.localizedDescription
                statusMessage = "Control action needs attention"
            }
        }
    }

    func runAutopilotNow() {
        if let action = controlSnapshot.section(.intelligence)?.actions.first(where: {
            $0.id == "ai.run-now" && $0.enabled
        }) {
            runControlAction(action.id)
            return
        }
        statusMessage = "AI Autopilot is reconciling remote library state"
        Task { await refresh() }
    }

    func setAutopilotEnabled(_ enabled: Bool) {
        preferences.aiAutopilotEnabled = enabled
        persistPreferences()
        setLibrary(enabled ? smartSort(library) : library.sorted {
            $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
        })
        statusMessage = enabled ? "AI Autopilot enabled" : "AI Autopilot paused on this device"
    }

    func updatePreferences(_ transform: (inout ClientPreferences) -> Void) {
        transform(&preferences)
        persistPreferences()
        configureAutomaticRefresh()
    }

    // MARK: - Artwork (F1)

    /// The downsampled poster for an item, from the memory/disk cache when
    /// present, otherwise downloaded once and stored. Decoding happens off
    /// the main actor inside `ArtworkCache`.
    func artworkImage(for item: MediaItem) async -> UIImage? {
        guard let session, let path = item.artworkUrl, !path.isEmpty else { return nil }
        let api = self.api
        do {
            return try await ArtworkCache.shared.image(
                for: item.mediaKey,
                artworkPath: path,
                targetPixelSize: ArtworkCache.defaultTargetPixelSize
            ) {
                try await api.loadArtwork(session: session, path: path)
            }
        } catch {
            return nil
        }
    }

    func streamURL(for item: MediaItem) throws -> URL? {
        guard let session else { return nil }
        return try api.absoluteURL(session: session, path: item.streamUrl)
    }

    // MARK: - Cast grants (F6c/F7a)

    func createCastGrant(for item: MediaItem) async throws -> CastGrant {
        guard let session else { throw CinaVaultAPIError.invalidResponse }
        if let cached = grantCache.grant(for: item.mediaKey) { return cached }
        let grant = try await api.createCastGrant(session: session, mediaKey: item.mediaKey)
        grantCache.store(grant, for: item.mediaKey)
        return grant
    }

    func clearError() {
        errorMessage = nil
    }

    /// Checks whether the server's agent is available and fetches its face.
    func loadAgent() {
        guard let session else { return }
        Task {
            do {
                let status = try await api.loadAgentStatus(session: session)
                var face: AgentFace?
                if status.hasFace {
                    face = try? await api.loadAgentFace(session: session)
                }
                guard self.session == session else { return }
                agent.status = status
                agent.face = status.hasFace ? (face ?? agent.face) : nil
                agent.error = nil
            } catch {
                guard self.session == session else { return }
                agent.error = agentMessage(for: error, fallback: "The agent is not available on this server yet.")
            }
        }
    }

    func sendAgentMessage(_ text: String) {
        guard let session, !agent.sending else { return }
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { return }
        agent.messages = Array((agent.messages + [AgentChatMessage(fromAgent: false, text: message)]).suffix(AgentState.maxMessages))
        agent.sending = true
        agent.error = nil
        Task {
            do {
                let reply = try await api.sendAgentMessage(session: session, message: message)
                // A reply that lands after sign-out belongs to the previous account.
                guard self.session == session else { return }
                agent.messages = Array((agent.messages + [AgentChatMessage(fromAgent: true, text: reply)]).suffix(AgentState.maxMessages))
                agent.sending = false
                agent.speakingUntil = Date().addingTimeInterval(AgentState.speakingSeconds(reply))
            } catch {
                guard self.session == session else { return }
                agent.sending = false
                agent.error = agentMessage(for: error, fallback: "The agent could not answer.")
            }
        }
    }

    func resetAgentConversation() {
        guard let session, !agent.sending else { return }
        agent.messages = []
        agent.error = nil
        agent.speakingUntil = .distantPast
        // Holding the composer until the server has reset keeps the next message in the new conversation.
        agent.sending = true
        Task {
            try? await api.resetAgent(session: session)
            guard self.session == session else { return }
            agent.sending = false
        }
    }

    /// The server's own explanation when it gave one, otherwise the system's.
    private func agentMessage(for error: Error, fallback: String) -> String {
        if case let CinaVaultAPIError.server(_, message) = error, !message.isEmpty {
            return message
        }
        return error.localizedDescription.isEmpty ? fallback : error.localizedDescription
    }

    private func setDestination(_ destination: AppDestination) {
        guard self.destination != destination else { return }
        self.destination = destination
        navigationRevision &+= 1
    }

    private func authenticate(
        status: String,
        operation: @escaping () async throws -> RemoteSession
    ) {
        loading = true
        errorMessage = nil
        statusMessage = status
        Task {
            do {
                let session = try await operation()
                try keychain.save(session)
                self.session = session
                loading = false
                statusMessage = "Secure account session established"
                configureAutomaticRefresh()
                await refresh()
            } catch {
                loading = false
                errorMessage = error.localizedDescription
                statusMessage = "Authentication failed"
            }
        }
    }

    /// Assigns the library and rebuilds every derived cache (F2 haystacks +
    /// sort keys, F8 counts) exactly once per assignment.
    private func setLibrary(_ items: [MediaItem]) {
        library = items
        rebuildDerivedLibraryState(for: items)
    }

    /// Rebuilds the cached search haystacks, title sort keys, and library
    /// counts for `items`. Called on every library assignment and, in
    /// `refresh()`, for the incoming payload before sorting.
    func rebuildDerivedLibraryState(for items: [MediaItem]) {
        var haystacks: [String: String] = [:]
        var sortKeys: [String: String] = [:]
        haystacks.reserveCapacity(items.count)
        sortKeys.reserveCapacity(items.count)
        for item in items {
            haystacks[item.mediaKey] = Self.searchHaystack(for: item)
            sortKeys[item.mediaKey] = item.title.lowercased()
        }
        searchHaystacks = haystacks
        titleSortKeys = sortKeys
        libraryCounts = LibraryCounts(
            missingArtwork: items.filter { $0.artworkUrl == nil }.count,
            missingArtworkOrEmpty: items.filter { $0.artworkUrl?.isEmpty != false }.count,
            unverified: items.filter { !$0.verified }.count,
            favorites: items.filter(\.favorite).count
        )
    }

    private func scheduleSearchDebounce() {
        searchDebounceTask?.cancel()
        let query = searchQuery
        searchDebounceTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            effectiveSearchQuery = query
        }
    }

    private func smartSort(_ items: [MediaItem]) -> [MediaItem] {
        items.sorted { left, right in
            if left.favorite != right.favorite { return left.favorite && !right.favorite }
            if left.verified != right.verified { return left.verified && !right.verified }
            if left.dateAdded != right.dateAdded { return left.dateAdded > right.dateAdded }
            let leftKey = titleSortKeys[left.mediaKey] ?? left.title.lowercased()
            let rightKey = titleSortKeys[right.mediaKey] ?? right.title.lowercased()
            return leftKey < rightKey
        }
    }

    private func persistPreferences() {
        if let data = try? JSONEncoder().encode(preferences) {
            UserDefaults.standard.set(data, forKey: preferencesKey)
        }
    }

    private func configureAutomaticRefresh() {
        automaticRefreshTask?.cancel()
        guard preferences.automaticRefreshEnabled, session != nil else { return }
        automaticRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            }
        }
    }

    // MARK: - Test seams

    /// Sets a session without going through Keychain/login.
    func setSessionForTesting(_ session: RemoteSession?) {
        self.session = session
    }

    /// Assigns a library (rebuilding derived state) without a server.
    func setLibraryForTesting(_ items: [MediaItem]) {
        setLibrary(items)
    }

    /// Sets the search query and applies it immediately, bypassing the
    /// 150 ms debounce (the `didSet` schedules one; cancel it after the
    /// assignment so it cannot re-apply the same query later).
    func setSearchQueryForTesting(_ query: String) {
        searchQuery = query
        searchDebounceTask?.cancel()
        effectiveSearchQuery = query
    }

    /// Sets the last-refresh timestamp without a server round-trip.
    func setLastRefreshDateForTesting(_ date: Date?) {
        lastRefreshDate = date
    }
}

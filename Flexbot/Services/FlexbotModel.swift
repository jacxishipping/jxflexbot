//
//  FlexbotModel.swift
//  Flexbot
//

import Foundation
import Observation

@Observable
@MainActor
final class FlexbotModel {
    // MARK: - Persisted state

    var filters: BlockFilters {
        didSet {
            if filters != oldValue {
                store.saveFilters(filters)
            }
        }
    }

    var acceptedBlocks: [AcceptedBlock] = [] {
        didSet {
            store.saveAcceptedBlocks(acceptedBlocks)
        }
    }

    var liveWarehouses: [Warehouse] = [] {
        didSet {
            store.saveLiveWarehouses(liveWarehouses)
        }
    }

    var demoMode: Bool {
        didSet {
            store.saveDemoMode(demoMode)
        }
    }

    // MARK: - Session state

    private(set) var accountSession: AccountSession?

    // MARK: - Scanner state

    var feed: [FeedItem] = []
    private(set) var isScanning = false
    private(set) var isAccepting = false
    private(set) var acceptingOfferID: String?
    var scanError: String?
    private(set) var lastScanAt: Date?
    private(set) var nextScanAt: Date?
    private(set) var scansCompleted = 0
    private(set) var offersSeen = 0
    private(set) var matchesFound = 0
    private(set) var blocksSecured = 0
    var securedBlock: AcceptedBlock?

    // MARK: - Account state

    private(set) var isRefreshingWarehouses = false
    var warehouseLoadError: String?

    // MARK: - Dependencies

    @ObservationIgnored private let store: SessionStore
    @ObservationIgnored private let authService: AmazonAuthService
    @ObservationIgnored private let apiClient: FlexAPIClient
    @ObservationIgnored private var demoGenerator: DemoOfferGenerator
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var isPreparingLiveScan = false
    @ObservationIgnored private var scanDelayAfterRateLimit: TimeInterval?
    @ObservationIgnored private var seenOfferIDs: Set<String> = []
    @ObservationIgnored private var matchedOfferIDs: Set<String> = []

    let scanInterval: TimeInterval = 2

    // MARK: - Init

    init(
        store: SessionStore = SessionStore(),
        authService: AmazonAuthService = AmazonAuthService(),
        apiClient: FlexAPIClient = FlexAPIClient(),
        demoGenerator: DemoOfferGenerator = DemoOfferGenerator()
    ) {
        let session = store.loadSession()
        let storedDemoMode = store.loadDemoMode()
        let useDemoMode = session == nil ? true : (storedDemoMode ?? false)
        let storedWarehouses = store.loadLiveWarehouses()
        let activeWarehouses = useDemoMode ? Warehouse.demoWarehouses : storedWarehouses
        let loadedFilters = store.loadFilters().normalised(for: activeWarehouses)

        self.store = store
        self.authService = authService
        self.apiClient = apiClient
        self.demoGenerator = demoGenerator
        self.accountSession = session
        self.liveWarehouses = storedWarehouses
        self.acceptedBlocks = store.loadAcceptedBlocks()
        self.demoMode = useDemoMode
        self.filters = loadedFilters
        self.warehouseLoadError = nil
    }

    // MARK: - Derived state

    var isConnected: Bool {
        accountSession != nil
    }

    var warehouses: [Warehouse] {
        demoMode ? Warehouse.demoWarehouses : liveWarehouses
    }

    var activeWarehouses: [Warehouse] {
        let ids = filters.warehouseIDs
        return warehouses.filter { ids.contains($0.id) }
    }

    var lastAcceptedBlock: AcceptedBlock? {
        acceptedBlocks.first
    }

    var modeTitle: String {
        demoMode ? "Demo Mode" : (isConnected ? "Live · Amazon Flex" : "Not connected")
    }

    var modeSystemImage: String {
        demoMode ? "sparkles" : (isConnected ? "antenna.radiowaves.left.and.right" : "exclamationmark.triangle.fill")
    }

    // MARK: - Scanner controls

    func toggleScanning() {
        if isScanning {
            stopScanning()
        } else {
            startScanning()
        }
    }

    func startScanning() {
        guard !isScanning, !isAccepting, !isPreparingLiveScan else { return }
        if !demoMode && !isConnected {
            scanError = "Connect Amazon Flex or switch on Demo Mode to start hunting."
            return
        }

        if !demoMode && liveWarehouses.isEmpty {
            // Load eligible warehouses before the first live scan.
            isPreparingLiveScan = true
            Task { [weak self] in
                guard let self else { return }
                await self.refreshWarehouses()
                self.isPreparingLiveScan = false
                guard self.isConnected, self.warehouseLoadError == nil else {
                    self.scanError = self.warehouseLoadError ?? "Couldn't load your Amazon Flex warehouses. Try again from Account."
                    return
                }
                self.beginScanLoop()
            }
            return
        }

        beginScanLoop()
    }

    private func beginScanLoop() {
        guard !isScanning, !isAccepting else { return }

        feed = []
        scansCompleted = 0
        offersSeen = 0
        matchesFound = 0
        blocksSecured = 0
        seenOfferIDs = []
        matchedOfferIDs = []
        scanError = nil
        securedBlock = nil
        lastScanAt = nil
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
        demoGenerator.reset()
        isScanning = true

        scanTask?.cancel()
        scanTask = Task { [weak self] in
            await self?.runScanLoop()
        }
    }

    func stopScanning() {
        isScanning = false
        isAccepting = false
        acceptingOfferID = nil
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
        scanTask?.cancel()
        scanTask = nil
    }

    private func haltScanning() {
        isScanning = false
        isAccepting = false
        acceptingOfferID = nil
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
    }

    func dismissSecuredBlock() {
        securedBlock = nil
    }

    // MARK: - Scan loop

    private func runScanLoop() async {
        while !Task.isCancelled && isScanning {
            await runScanOnce()
            guard isScanning, !Task.isCancelled else { break }

            let delay = scanDelayAfterRateLimit ?? scanInterval
            scanDelayAfterRateLimit = nil
            nextScanAt = Date().addingTimeInterval(delay)

            do {
                try await Task.sleep(for: .milliseconds(Int(delay * 1000)))
            } catch {
                break
            }
        }

        if !isScanning {
            nextScanAt = nil
        }
    }

    private func runScanOnce() async {
        let scanStartedAt = Date()

        do {
            if demoMode {
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled, isScanning else { return }
                let simulated = demoGenerator.nextOffers(
                    filters: filters,
                    warehouses: Warehouse.demoWarehouses,
                    now: Date()
                )
                lastScanAt = Date()
                scansCompleted += 1
                scanError = nil
                await processOffers(simulated, now: scanStartedAt)
            } else {
                let offers = try await withAuthorizedSession { session in
                    try await apiClient.fetchOffers(
                        session: session,
                        warehouses: liveWarehouses,
                        filters: filters
                    )
                }
                guard !Task.isCancelled, isScanning else { return }
                lastScanAt = Date()
                scansCompleted += 1
                scanError = nil
                await processOffers(offers, now: scanStartedAt)
            }
        } catch {
            handleScanError(error)
        }
    }

    private func withAuthorizedSession<T>(_ operation: (AccountSession) async throws -> T) async throws -> T {
        guard let session = accountSession else {
            throw AmazonAuthError.sessionExpired
        }

        do {
            return try await operation(session)
        } catch let error as FlexAPIError {
            if case .unauthorized = error {
                let refreshed = try await authService.refresh(session)
                accountSession = refreshed
                store.saveSession(refreshed)
                return try await operation(refreshed)
            }
            throw error
        }
    }

    private func handleScanError(_ error: Error) {
        if Task.isCancelled || error is CancellationError {
            return
        }

        if let authError = error as? AmazonAuthError {
            scanError = authError.errorDescription
            if case .sessionExpired = authError {
                haltScanning()
            } else {
                scanDelayAfterRateLimit = 5
            }
            return
        }

        guard let apiError = error as? FlexAPIError else {
            scanError = FlexAPIError.friendlyMessage(for: error)
            scanDelayAfterRateLimit = 5
            return
        }

        switch apiError {
        case .unauthorized:
            scanError = "Your Amazon session expired. Reconnect in Account."
            haltScanning()
        case .verificationRequired:
            scanError = "Amazon asked for a verification challenge. Open Account and reconnect, then hunt again."
            haltScanning()
        case .rateLimited:
            scanError = "Amazon is rate limiting scans. Cooling down for 15 seconds."
            scanDelayAfterRateLimit = 15
        case .network(let message):
            scanError = "\(message) Retrying…"
            scanDelayAfterRateLimit = 5
        case .offerUnavailable:
            scanError = "That block was no longer available."
        case .invalidResponse, .server, .decoding:
            scanError = FlexAPIError.friendlyMessage(for: apiError)
            scanDelayAfterRateLimit = 5
        }
    }

    // MARK: - Offer evaluation and acceptance

    private func processOffers(_ offers: [BlockOffer], now: Date) async {
        guard isScanning, !offers.isEmpty else { return }

        var candidates: [BlockOffer] = []

        for offer in offers {
            if seenOfferIDs.insert(offer.offerId).inserted {
                offersSeen += 1
            }
            if registerOffer(offer, now: now) {
                candidates.append(offer)
            }
        }

        for candidate in candidates {
            guard isScanning, !isAccepting else { break }
            await attemptAccept(candidate)
            if !isScanning {
                break
            }
        }
    }

    /// Records or refreshes one feed row. Returns `true` when the offer should be accepted now.
    private func registerOffer(_ offer: BlockOffer, now: Date) -> Bool {
        let result = BlockMatcher.evaluate(offer, filters: filters, calendar: .current)
        let desiredOutcome: OfferOutcome = result.isMatch ? .matched : .skipped
        let desiredReason = result.reason

        if let index = feed.firstIndex(where: { $0.offer.offerId == offer.offerId }) {
            let existing = feed[index]
            if existing.outcome == .accepted {
                return false
            }
            if existing.outcome == desiredOutcome && existing.reason == desiredReason {
                return false
            }

            feed[index].offer = offer
            feed[index].outcome = desiredOutcome
            feed[index].reason = desiredReason
            feed[index].timestamp = now
            moveFeedItemToFront(at: index)
        } else {
            feed.insert(
                FeedItem(offer: offer, outcome: desiredOutcome, reason: desiredReason, timestamp: now),
                at: 0
            )
            if feed.count > 60 {
                feed.removeLast(feed.count - 60)
            }
        }

        guard desiredOutcome == .matched else { return false }

        if matchedOfferIDs.insert(offer.offerId).inserted {
            matchesFound += 1
        }
        return true
    }

    private func moveFeedItemToFront(at index: Int) {
        guard index > 0, index < feed.count else { return }
        let item = feed.remove(at: index)
        feed.insert(item, at: 0)
    }

    private func attemptAccept(_ offer: BlockOffer) async {
        isAccepting = true
        acceptingOfferID = offer.offerId
        defer {
            isAccepting = false
            acceptingOfferID = nil
        }

        do {
            if demoMode {
                try? await Task.sleep(for: .milliseconds(550))
                guard !Task.isCancelled, isScanning else { return }
            } else {
                try await withAuthorizedSession { session in
                    try await apiClient.acceptOffer(session: session, offerId: offer.offerId)
                }
                guard !Task.isCancelled, isScanning else { return }
            }

            let acceptedAt = Date()
            updateFeedItem(offerId: offer.offerId) { item in
                item.outcome = .accepted
                item.reason = "Accepted automatically"
                item.timestamp = acceptedAt
            }

            let accepted = AcceptedBlock(offer: offer, acceptedAt: acceptedAt)
            acceptedBlocks.insert(accepted, at: 0)
            blocksSecured += 1
            securedBlock = accepted
            haltScanning()
        } catch {
            if Task.isCancelled || error is CancellationError {
                return
            }

            let message = FlexAPIError.friendlyMessage(for: error)
            updateFeedItem(offerId: offer.offerId) { item in
                item.outcome = .failed
                item.reason = "Accept failed: \(message)"
                item.timestamp = Date()
            }

            if let apiError = error as? FlexAPIError {
                switch apiError {
                case .unauthorized:
                    scanError = "Your Amazon session expired. Reconnect in Account."
                    haltScanning()
                case .verificationRequired:
                    scanError = "Amazon asked for a verification challenge. Open Account and reconnect, then hunt again."
                    haltScanning()
                case .rateLimited:
                    scanError = "Amazon is rate limiting accepts. Cooling down for 15 seconds."
                    scanDelayAfterRateLimit = 15
                case .network(let networkMessage):
                    scanError = "\(networkMessage) Trying the next matching block…"
                case .offerUnavailable:
                    scanError = "A matching block was taken before Flexbot could accept it."
                default:
                    scanError = "Couldn't accept \(offer.payText) block: \(message)"
                }
            } else if let authError = error as? AmazonAuthError {
                scanError = authError.errorDescription
                if case .sessionExpired = authError {
                    haltScanning()
                }
            } else {
                scanError = "Couldn't accept the block: \(message)"
            }
        }
    }

    private func updateFeedItem(offerId: String, transform: (inout FeedItem) -> Void) {
        guard let index = feed.firstIndex(where: { $0.offer.offerId == offerId }) else { return }
        transform(&feed[index])
    }

    // MARK: - Filters and warehouses

    func toggleWarehouse(_ id: String) {
        var selected = filters.warehouseIDs
        if selected.contains(id) {
            guard selected.count > 1 else { return }
            selected.remove(id)
        } else {
            selected.insert(id)
        }
        filters.warehouseIDs = selected
    }

    func selectAllWarehouses() {
        let ids = Set(warehouses.map(\.id))
        guard !ids.isEmpty else { return }
        filters.warehouseIDs = ids
    }

    func resetFilters() {
        var reset = BlockFilters.default
        reset = reset.normalised(for: warehouses)
        filters = reset
    }

    private func normalizeWarehouseSelection() {
        let normalised = filters.normalised(for: warehouses)
        if normalised != filters {
            filters = normalised
        }
    }

    // MARK: - Account

    func setDemoMode(_ enabled: Bool) {
        guard enabled != demoMode else { return }
        if !enabled && !isConnected {
            return
        }
        if isScanning {
            stopScanning()
        }
        demoMode = enabled
        scanError = nil
        warehouseLoadError = nil
        normalizeWarehouseSelection()

        if !enabled && liveWarehouses.isEmpty {
            Task { [weak self] in
                await self?.refreshWarehouses()
            }
        }
    }

    func completeAmazonSignIn(_ result: AmazonSignInResult) async throws {
        let session = try await authService.completeSignIn(
            registrationToken: result.registrationToken,
            cookieHeader: result.cookieHeader
        )

        if isScanning {
            stopScanning()
        }
        accountSession = session
        store.saveSession(session)
        demoMode = false
        scanError = nil
        normalizeWarehouseSelection()
        await refreshWarehouses()
    }

    func refreshWarehouses() async {
        guard accountSession != nil else {
            liveWarehouses = []
            warehouseLoadError = nil
            return
        }

        isRefreshingWarehouses = true
        defer { isRefreshingWarehouses = false }

        do {
            let fetched = try await withAuthorizedSession { session in
                try await apiClient.fetchWarehouses(session: session)
            }
            liveWarehouses = fetched
            warehouseLoadError = nil
            normalizeWarehouseSelection()
        } catch {
            warehouseLoadError = FlexAPIError.friendlyMessage(for: error)
        }
    }

    func disconnectAmazon() {
        if isScanning {
            stopScanning()
        }
        accountSession = nil
        store.clearSession()
        liveWarehouses = []
        warehouseLoadError = nil
        demoMode = true
        scanError = nil
        normalizeWarehouseSelection()
    }
}

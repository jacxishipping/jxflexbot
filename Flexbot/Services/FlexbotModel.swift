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

    var captchaSolverBaseURL: String {
        didSet {
            if captchaSolverBaseURL != oldValue {
                store.saveCaptchaSolverBaseURL(captchaSolverBaseURL)
            }
        }
    }

    private(set) var captchaStats: CaptchaSolverStats {
        didSet {
            store.saveCaptchaStats(captchaStats)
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

    // MARK: - CAPTCHA state

    private(set) var captchaPhase: CaptchaPhase = .idle
    private(set) var pendingCaptcha: PendingCaptcha?
    var captchaAlertMessage: String?
    var captchaConfigError: String?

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
        let storedSolverURL = store.loadCaptchaSolverBaseURL() ?? CaptchaSolverClient.defaultBaseURLString
        let storedCaptchaStats = store.loadCaptchaStats()

        self.store = store
        self.authService = authService
        self.apiClient = apiClient
        self.demoGenerator = demoGenerator
        self.accountSession = session
        self.liveWarehouses = storedWarehouses
        self.acceptedBlocks = store.loadAcceptedBlocks()
        self.demoMode = useDemoMode
        self.filters = loadedFilters
        self.captchaSolverBaseURL = storedSolverURL
        self.captchaStats = storedCaptchaStats
        self.warehouseLoadError = nil
        self.captchaConfigError = nil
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

    var isCaptchaSolving: Bool {
        captchaPhase.isBusy
    }

    var canRetryCaptcha: Bool {
        guard !isCaptchaSolving else { return false }
        if pendingCaptcha != nil {
            return !demoMode && isConnected
        }
        return captchaPhase.isPaused
    }

    var isCaptchaAPIKeyConfigured: Bool {
        guard let key = ApiKeyManager.shared.get(key: CaptchaSolverClient.apiKeyName) else {
            return false
        }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        guard !isScanning, !isAccepting, !isPreparingLiveScan, !isCaptchaSolving else { return }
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
                    self.scanError = self.warehouseLoadError ?? "Couldn't load your Amazon Flex warehouses. Try again from Settings."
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
        pendingCaptcha = nil
        captchaAlertMessage = nil
        if captchaPhase.isPaused {
            captchaPhase = .idle
        }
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
        if captchaPhase.isBusy {
            captchaPhase = .idle
        }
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
                let offers = try await withCaptchaRetry(origin: .offerRefresh) { session in
                    try await self.apiClient.fetchOffers(
                        session: session,
                        warehouses: self.liveWarehouses,
                        filters: self.filters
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
        if Task.isCancelled || isCancellation(error) {
            return
        }

        if let resolutionError = error as? CaptchaResolutionError {
            scanError = resolutionError.errorDescription
            haltScanning()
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
            scanError = "Your Amazon session expired. Reconnect in Settings."
            haltScanning()
        case .verificationRequired, .captchaRequired:
            scanError = "Amazon asked for a verification challenge. Open Settings and reconnect, then hunt again."
            haltScanning()
        case .captchaValidationFailed(let message):
            scanError = message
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
                try await withCaptchaRetry(origin: .acceptOffer) { session in
                    try await self.apiClient.acceptOffer(session: session, offerId: offer.offerId)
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
            if Task.isCancelled || isCancellation(error) {
                return
            }

            if let captchaError = error as? CaptchaResolutionError {
                let message = captchaError.errorDescription ?? "Amazon verification is needed."
                updateFeedItem(offerId: offer.offerId) { item in
                    item.outcome = .failed
                    item.reason = "CAPTCHA: \(message)"
                    item.timestamp = Date()
                }
                scanError = message
                haltScanning()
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
                    scanError = "Your Amazon session expired. Reconnect in Settings."
                    haltScanning()
                case .verificationRequired, .captchaRequired:
                    scanError = "Amazon asked for a verification challenge. Open Settings and reconnect, then hunt again."
                    haltScanning()
                case .captchaValidationFailed(let captchaMessage):
                    scanError = captchaMessage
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

    // MARK: - CAPTCHA handling

    private struct WebCaptchaResolution {
        let uniqueValidationId: String
        let kind: CaptchaChallengeKind
    }

    /// Runs a Flex request and, if Amazon answers with a verification redirect, solves it and retries once.
    private func withCaptchaRetry<T>(
        origin: CaptchaOrigin,
        operation: @escaping (AccountSession) async throws -> T
    ) async throws -> T {
        do {
            return try await withAuthorizedSession(operation)
        } catch let error as FlexAPIError {
            guard case .captchaRequired(let challenge) = error else {
                throw error
            }

            let attemptStartedAt = beginCaptchaAttempt(origin: origin)
            let resolution: WebCaptchaResolution

            do {
                guard let session = accountSession else {
                    throw AmazonAuthError.sessionExpired
                }

                resolution = try await solveWebCaptcha(
                    pageURL: challenge.redirectURL,
                    cookieHeader: session.cookieHeader,
                    origin: origin,
                    attemptStartedAt: attemptStartedAt
                )

                try await withAuthorizedSession { session in
                    try await apiClient.validateChallenge(
                        session: session,
                        uniqueValidationId: resolution.uniqueValidationId
                    )
                }
            } catch {
                if Task.isCancelled || isCancellation(error) {
                    captchaPhase = .idle
                    throw CancellationError()
                }
                let message = captchaMessage(for: error)
                markCaptchaFailure(
                    message,
                    origin: origin,
                    pageURL: challenge.redirectURL,
                    notify: true
                )
                throw CaptchaResolutionError.paused(
                    message: message,
                    pageURL: challenge.redirectURL,
                    origin: origin
                )
            }

            markCaptchaSuccess(
                kind: resolution.kind,
                origin: origin,
                startedAt: attemptStartedAt
            )

            do {
                return try await withAuthorizedSession(operation)
            } catch let retryError as FlexAPIError where isCaptchaRequired(retryError) {
                let message = CaptchaResolutionError.rechallenged.errorDescription
                    ?? "Amazon asked for another CAPTCHA right after Flexbot solved it."
                markCaptchaFailure(
                    message,
                    origin: origin,
                    pageURL: challenge.redirectURL,
                    notify: true
                )
                throw CaptchaResolutionError.paused(
                    message: message,
                    pageURL: challenge.redirectURL,
                    origin: origin
                )
            }
        }
    }

    private func solveWebCaptcha(
        pageURL: URL,
        cookieHeader: String,
        origin: CaptchaOrigin,
        attemptStartedAt: Date
    ) async throws -> WebCaptchaResolution {
        let client = try makeCaptchaSolverClient()
        captchaPhase = .detecting(origin: origin, startedAt: attemptStartedAt)

        let runner = CaptchaWebChallengeRunner()
        let completion = try await runner.run(pageURL: pageURL, cookieHeader: cookieHeader) { [weak self] challenge in
            guard let self else { throw CancellationError() }
            return try await self.solveDetectedCaptcha(
                challenge,
                cookieHeader: cookieHeader,
                client: client,
                origin: origin,
                attemptStartedAt: attemptStartedAt
            )
        }

        let uniqueValidationId = FlexCaptchaTokenParser.uniqueValidationId(from: completion.finalURL)
            ?? completion.fallbackToken
        guard let uniqueValidationId, !uniqueValidationId.isEmpty else {
            throw CaptchaResolutionError.failed(
                "Amazon finished verification, but Flexbot couldn't read the result. Tap Retry to try a fresh challenge."
            )
        }

        return WebCaptchaResolution(
            uniqueValidationId: uniqueValidationId,
            kind: completion.lastChallengeKind ?? .arkose
        )
    }

    private func solveDetectedCaptcha(
        _ challenge: CaptchaChallenge,
        cookieHeader: String,
        client: CaptchaSolverClient,
        origin: CaptchaOrigin,
        attemptStartedAt: Date
    ) async throws -> CaptchaSolution {
        captchaPhase = .solving(kind: challenge.kind, origin: origin, startedAt: attemptStartedAt)
        let prepared = try await CaptchaImageLoader.prepare(challenge, cookieHeader: cookieHeader)
        return try await client.solve(prepared)
    }

    private func makeCaptchaSolverClient() throws -> CaptchaSolverClient {
        guard let rawKey = ApiKeyManager.shared.get(key: CaptchaSolverClient.apiKeyName)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !rawKey.isEmpty else {
            throw CaptchaSolverError.missingAPIKey
        }
        guard let baseURL = CaptchaSolverClient.normalizedBaseURL(captchaSolverBaseURL) else {
            throw CaptchaSolverError.invalidServiceURL
        }
        return CaptchaSolverClient(baseURL: baseURL, apiKey: rawKey)
    }

    /// Solves a CAPTCHA detected in the in-app Amazon sign-in sheet.
    func solveCaptchaDuringSignIn(_ challenge: CaptchaChallenge, cookieHeader: String) async -> CaptchaSolution? {
        if Task.isCancelled {
            return nil
        }

        let attemptStartedAt = beginCaptchaAttempt(origin: .signIn)

        do {
            let client = try makeCaptchaSolverClient()
            let prepared = try await CaptchaImageLoader.prepare(challenge, cookieHeader: cookieHeader)
            captchaPhase = .solving(kind: prepared.kind, origin: .signIn, startedAt: attemptStartedAt)
            let solution = try await client.solve(prepared)

            if Task.isCancelled {
                captchaPhase = .idle
                return nil
            }

            markCaptchaSuccess(kind: prepared.kind, origin: .signIn, startedAt: attemptStartedAt)
            return solution
        } catch {
            if Task.isCancelled || isCancellation(error) {
                captchaPhase = .idle
                return nil
            }
            let message = captchaMessage(for: error)
            markCaptchaFailure(message, origin: .signIn, pageURL: nil, notify: false)
            return nil
        }
    }

    /// Records a failure that happened after the solver returned, such as being unable to place the answer on the page.
    func noteCaptchaFailure(_ message: String, origin: CaptchaOrigin = .signIn) {
        guard !isCaptchaSolving else { return }
        markCaptchaFailure(message, origin: origin, pageURL: nil, notify: false)
    }

    /// Clears a stale sign-in notice when the Amazon sign-in sheet is opened fresh.
    func clearSignInCaptchaStatus() {
        if case .paused(_, let origin, _) = captchaPhase, origin == .signIn {
            captchaPhase = .idle
        }
    }

    func dismissCaptchaAlert() {
        captchaAlertMessage = nil
    }

    @discardableResult
    func updateCaptchaSolverBaseURL(_ raw: String) -> String? {
        guard let normalized = CaptchaSolverClient.normalizedBaseURLString(raw) else {
            let message = "Enter a full https:// address, for example https://api.2captcha.com."
            captchaConfigError = message
            return message
        }
        captchaConfigError = nil
        captchaSolverBaseURL = normalized
        return nil
    }

    func resetCaptchaSolverBaseURL() {
        captchaConfigError = nil
        captchaSolverBaseURL = CaptchaSolverClient.defaultBaseURLString
    }

    /// Re-runs the paused verification, or resumes hunting when there is no stored page to replay.
    func retryCaptchaSolving() async {
        guard !isCaptchaSolving else { return }
        captchaAlertMessage = nil

        if let pending = pendingCaptcha {
            guard !demoMode, isConnected, let session = accountSession else {
                let message = "Connect Amazon Flex in Settings before retrying this verification."
                markCaptchaFailure(message, origin: pending.origin, pageURL: pending.pageURL, notify: false)
                return
            }

            let attemptStartedAt = beginCaptchaAttempt(origin: pending.origin)

            do {
                let resolution = try await solveWebCaptcha(
                    pageURL: pending.pageURL,
                    cookieHeader: session.cookieHeader,
                    origin: pending.origin,
                    attemptStartedAt: attemptStartedAt
                )

                try await withAuthorizedSession { session in
                    try await apiClient.validateChallenge(
                        session: session,
                        uniqueValidationId: resolution.uniqueValidationId
                    )
                }

                markCaptchaSuccess(
                    kind: resolution.kind,
                    origin: pending.origin,
                    startedAt: attemptStartedAt
                )
                scanError = nil

                if isConnected, !demoMode, !isScanning {
                    startScanning()
                }
            } catch {
                if Task.isCancelled || isCancellation(error) {
                    captchaPhase = .idle
                    return
                }
                let message = captchaMessage(for: error)
                markCaptchaFailure(
                    message,
                    origin: pending.origin,
                    pageURL: pending.pageURL,
                    notify: false
                )
                scanError = message
            }
            return
        }

        guard captchaPhase.isPaused else { return }
        captchaPhase = .idle
        scanError = nil
        if !demoMode, isConnected, !isScanning {
            startScanning()
        }
    }

    private func beginCaptchaAttempt(origin: CaptchaOrigin) -> Date {
        let startedAt = Date()
        captchaStats.attempts += 1
        captchaStats.lastAttemptAt = startedAt
        captchaPhase = .detecting(origin: origin, startedAt: startedAt)
        captchaAlertMessage = nil
        return startedAt
    }

    private func markCaptchaSuccess(
        kind: CaptchaChallengeKind,
        origin: CaptchaOrigin,
        startedAt: Date
    ) {
        let now = Date()
        let duration = max(0, now.timeIntervalSince(startedAt))
        captchaStats.successes += 1
        captchaStats.lastSuccessAt = now
        captchaStats.lastSolveDuration = duration
        captchaPhase = .succeeded(kind: kind, origin: origin, at: now, duration: duration)
        pendingCaptcha = nil
        captchaAlertMessage = nil
    }

    private func markCaptchaFailure(
        _ message: String,
        origin: CaptchaOrigin,
        pageURL: URL?,
        notify: Bool
    ) {
        let now = Date()
        captchaStats.failures += 1
        captchaStats.lastFailureAt = now
        captchaStats.lastFailureMessage = message
        captchaPhase = .paused(message: message, origin: origin, at: now)
        if let pageURL {
            pendingCaptcha = PendingCaptcha(pageURL: pageURL, origin: origin, createdAt: now)
        } else if origin == .signIn {
            pendingCaptcha = nil
        }
        if notify {
            captchaAlertMessage = message
        }
    }

    private func captchaMessage(for error: Error) -> String {
        if let resolution = error as? CaptchaResolutionError {
            return resolution.errorDescription ?? "Amazon verification failed."
        }
        if let runner = error as? CaptchaWebRunnerError {
            return runner.errorDescription ?? "Amazon verification failed."
        }
        if let solver = error as? CaptchaSolverError {
            return solver.errorDescription ?? "CAPTCHA solving failed."
        }
        if let auth = error as? AmazonAuthError {
            return auth.errorDescription ?? "Amazon sign-in failed."
        }
        return FlexAPIError.friendlyMessage(for: error)
    }

    private func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        if let solver = error as? CaptchaSolverError, case .cancelled = solver {
            return true
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return true
        }
        return false
    }

    private func isCaptchaRequired(_ error: FlexAPIError) -> Bool {
        if case .captchaRequired = error { return true }
        return false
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
        captchaAlertMessage = nil
        if enabled {
            pendingCaptcha = nil
            if captchaPhase.isPaused {
                captchaPhase = .idle
            }
        }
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
        captchaAlertMessage = nil
        if captchaPhase.isPaused, pendingCaptcha == nil {
            captchaPhase = .idle
        }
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
        pendingCaptcha = nil
        captchaAlertMessage = nil
        captchaPhase = .idle
        normalizeWarehouseSelection()
    }
}

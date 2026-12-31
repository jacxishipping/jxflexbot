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
                scheduleCloudWorkerSync()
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
            scheduleCloudWorkerSync()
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

    private(set) var telegramChatID: String = ""

    // MARK: - Session state

    private(set) var accountSession: AccountSession?

    // MARK: - Scanner state

    var feed: [FeedItem] = []
    private(set) var isScanning = false
    private(set) var isHuntingPaused = false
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

    // MARK: - Telegram state

    private(set) var telegramBotUsername: String?
    private(set) var telegramFeedback: String?
    private(set) var telegramLastError: String?
    private(set) var telegramPollingError: String?
    private(set) var telegramIsBusy = false
    private(set) var telegramLastVerifiedAt: Date?

    // MARK: - Cloud worker state

    private(set) var cloudWorkerURL: String = ""
    private(set) var cloudWorkerStatus: CloudWorkerStatus?
    private(set) var cloudWorkerError: String?
    private(set) var cloudWorkerFeedback: String?
    private(set) var cloudWorkerLastContactAt: Date?
    private(set) var cloudWorkerIsBusy = false

    // MARK: - Activity state

    private(set) var activityRecords: [ActivityRecord] = [] {
        didSet {
            store.saveActivityRecords(activityRecords)
        }
    }

    private(set) var localActivityDays: [String: ActivityDayStats] = [:] {
        didSet {
            store.saveLocalActivityDays(localActivityDays)
        }
    }

    private(set) var workerActivityDays: [String: ActivityDayStats] = [:] {
        didSet {
            store.saveWorkerActivityDays(workerActivityDays)
        }
    }

    var schedule: ScheduleSettings {
        didSet {
            if schedule != oldValue {
                store.saveSchedule(schedule)
                scheduleDidChange()
            }
        }
    }

    private(set) var localSnoozeUntil: Date? {
        didSet {
            store.saveLocalSnoozeUntil(localSnoozeUntil)
        }
    }

    private(set) var localSchedulePauseTitle: String?
    private(set) var localSchedulePauseLabel: String?
    private(set) var localSchedulePauseDetail: String?

    private(set) var weeklyEarningsGoal: Double? {
        didSet {
            store.saveWeeklyEarningsGoal(weeklyEarningsGoal)
        }
    }

    private(set) var blockLogEntries: [String: BlockLogEntry] = [:] {
        didSet {
            store.saveBlockLogEntries(blockLogEntries)
        }
    }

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
    @ObservationIgnored private var missedAlertOfferIDs: Set<String> = []
    @ObservationIgnored private var telegramLastUpdateID: Int = 0
    @ObservationIgnored private var isAppActive = false
    @ObservationIgnored private var isTelegramPollingSuspended = false
    @ObservationIgnored private var telegramPollTask: Task<Void, Never>?
    @ObservationIgnored private var cloudWorkerToken: String?
    @ObservationIgnored private var cloudWorkerPollTask: Task<Void, Never>?
    @ObservationIgnored private var cloudWorkerSyncTask: Task<Void, Never>?
    @ObservationIgnored private var syncedWorkerActivityRevision: Int?
    @ObservationIgnored private var needsWorkerActivityClear = false
    @ObservationIgnored private var isSyncingWorkerActivity = false
    @ObservationIgnored private var pendingForcedActivitySync = false
    @ObservationIgnored private var digestTask: Task<Void, Never>?
    @ObservationIgnored private var lastDigestDayKey: String?
    @ObservationIgnored private var lastWeeklySummaryWeekKey: String?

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
        self.telegramChatID = store.loadTelegramChatID() ?? ""
        self.telegramLastUpdateID = store.loadTelegramLastUpdateID()
        self.cloudWorkerURL = store.loadCloudWorkerURL() ?? ""
        self.cloudWorkerToken = store.loadCloudWorkerToken()
        self.activityRecords = store.loadActivityRecords()
        self.localActivityDays = store.loadLocalActivityDays()
        self.workerActivityDays = store.loadWorkerActivityDays()
        self.schedule = store.loadSchedule()
        self.localSnoozeUntil = store.loadLocalSnoozeUntil()
        self.lastDigestDayKey = store.loadLastDigestDayKey()
        self.weeklyEarningsGoal = store.loadWeeklyEarningsGoal()
        self.blockLogEntries = store.loadBlockLogEntries()
        self.lastWeeklySummaryWeekKey = store.loadLastWeeklySummaryWeekKey()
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

    var isTelegramTokenConfigured: Bool {
        telegramToken() != nil
    }

    var isTelegramConnected: Bool {
        isTelegramTokenConfigured && !telegramChatID.isEmpty
    }

    var activeSnoozeUntil: Date? {
        if isCloudWorkerActive {
            return cloudWorkerStatus?.snoozeUntil
        }
        return localSnoozeUntil
    }

    var activeSnoozeUntilFuture: Date? {
        guard let until = activeSnoozeUntil, until > Date() else { return nil }
        return until
    }

    var isSnoozed: Bool {
        activeSnoozeUntilFuture != nil
    }

    var snoozeUntilText: String? {
        guard let until = activeSnoozeUntilFuture else { return nil }
        return until.formatted(date: .omitted, time: .shortened)
    }

    var isSchedulePausedLocally: Bool {
        isScanning && localSchedulePauseTitle != nil
    }

    var telegramDisplayError: String? {
        telegramLastError ?? telegramPollingError
    }

    var isCloudWorkerPaired: Bool {
        !cloudWorkerURL.isEmpty && cloudWorkerToken != nil
    }

    var isCloudWorkerActive: Bool {
        isCloudWorkerPaired && !demoMode && isConnected
    }

    var isCloudWorkerOffline: Bool {
        guard isCloudWorkerPaired else { return false }
        if let error = cloudWorkerError, !error.isEmpty { return true }
        guard let heartbeat = cloudWorkerStatus?.heartbeatAt else { return false }
        return Date().timeIntervalSince(heartbeat) > 12
    }

    private var cloudWorkerHandlesTelegram: Bool {
        isCloudWorkerPaired && telegramToken() != nil && !telegramChatID.isEmpty
    }

    var cloudWorkerOfflineMessage: String {
        if let error = cloudWorkerError, !error.isEmpty {
            return error
        }
        if let heartbeat = cloudWorkerStatus?.heartbeatAt {
            let seconds = max(0, Int(Date().timeIntervalSince(heartbeat)))
            return "Cloud worker hasn't checked in for \(seconds)s. It may be offline or restarting."
        }
        return "Cloud worker hasn't checked in yet."
    }

    var cloudWorkerHeartbeatText: String {
        guard let heartbeat = cloudWorkerStatus?.heartbeatAt else { return "No heartbeat yet" }
        let seconds = max(0, Int(Date().timeIntervalSince(heartbeat)))
        if seconds <= 2 { return "Just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m ago" }
        return "\(minutes / 60)h ago"
    }

    var cloudWorkerLastScanText: String {
        guard let lastScanAt = cloudWorkerStatus?.lastScanAt else { return "Not yet" }
        return lastScanAt.formatted(date: .omitted, time: .shortened)
    }

    var hasSecuredCurrentHunt: Bool {
        if isCloudWorkerActive {
            return cloudWorkerStatus?.kind == .secured
        }
        return blocksSecured > 0
            && !isScanning
            && !captchaPhase.isBusy
            && !captchaPhase.isPaused
            && !isHuntingPaused
    }

    var workerStateTitle: String {
        if isCloudWorkerActive {
            if isCloudWorkerOffline { return "Cloud worker offline" }
            guard let status = cloudWorkerStatus else { return "Cloud worker connecting" }
            switch status.kind {
            case .hunting: return "Hunting blocks"
            case .paused: return "Hunting paused"
            case .secured: return "Block secured"
            case .reconnecting: return "Reconnecting to Amazon"
            case .sessionExpired: return "Amazon session expired"
            case .verificationRequired: return "Verification required"
            case .error: return "Cloud worker error"
            case .idle: return "Cloud worker idle"
            case .scheduledPause: return "Outside scan window"
            case .snoozed: return "Snoozed"
            }
        }
        if isCaptchaSolving { return "Solving CAPTCHA" }
        if isAccepting { return "Securing your block" }
        if isScanning {
            if let localSchedulePauseTitle { return localSchedulePauseTitle }
            return "Hunting blocks"
        }
        if isHuntingPaused { return "Hunting paused" }
        if hasSecuredCurrentHunt { return "Block secured" }
        if captchaPhase.isPaused { return "Verification paused" }
        return "Ready to hunt"
    }

    var workerStateLabel: String {
        if isCloudWorkerActive {
            if isCloudWorkerOffline { return "Offline" }
            guard let status = cloudWorkerStatus else { return "Connecting" }
            if status.isPaused { return status.kind == .secured ? "Secured" : "Paused" }
            if status.isAccepting { return "Accepting" }
            if status.isScanning { return "Scanning" }
            switch status.kind {
            case .reconnecting: return "Reconnecting"
            case .sessionExpired, .verificationRequired, .error: return "Attention"
            case .scheduledPause: return "Scheduled"
            case .snoozed: return "Snoozed"
            default: return "Idle"
            }
        }
        if isCaptchaSolving { return "Verifying" }
        if isAccepting { return "Accepting" }
        if isScanning { return localSchedulePauseLabel ?? "Scanning" }
        if isHuntingPaused { return "Paused" }
        if hasSecuredCurrentHunt { return "Secured" }
        if captchaPhase.isPaused { return "Paused" }
        return "Idle"
    }

    var warehouseSelectionSummary: String {
        let total = warehouses.count
        if total == 0 {
            return demoMode ? "No warehouses" : "No warehouses loaded"
        }
        let selected = activeWarehouses.count
        if selected >= total {
            return "All \(total) warehouses"
        }
        return "\(selected) of \(total) warehouses"
    }

    var telegramWorkerSnapshot: TelegramWorkerSnapshot {
        if isCloudWorkerActive {
            let status = cloudWorkerStatus
            return TelegramWorkerSnapshot(
                stateTitle: workerStateTitle,
                modeTitle: "Cloud worker · Amazon Flex",
                isConnected: isConnected,
                scans: status?.scansToday ?? 0,
                offersSeen: status?.offersSeenToday ?? 0,
                matches: status?.matchesToday ?? 0,
                secured: status?.securedToday ?? 0,
                lastScanAt: status?.lastScanAt,
                filters: filters,
                warehouseSummary: warehouseSelectionSummary
            )
        }
        return TelegramWorkerSnapshot(
            stateTitle: workerStateTitle,
            modeTitle: modeTitle,
            isConnected: isConnected,
            scans: scansCompleted,
            offersSeen: offersSeen,
            matches: matchesFound,
            secured: blocksSecured,
            lastScanAt: lastScanAt,
            filters: filters,
            warehouseSummary: warehouseSelectionSummary
        )
    }

    // MARK: - Scanner controls

    func toggleScanning() {
        if isScanning {
            stopScanning()
        } else if isHuntingPaused {
            resumeScanning()
        } else {
            startScanning()
        }
    }

    func startScanning() {
        prepareAndStart(resetSession: true)
    }

    private func prepareAndStart(resetSession: Bool) {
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
                self.beginScanLoop(resetSession: resetSession)
            }
            return
        }

        beginScanLoop(resetSession: resetSession)
    }

    /// Pauses hunting while keeping the current hunt's feed and counters.
    func pauseHunting() {
        guard isScanning, !isAccepting else { return }
        isHuntingPaused = true
        isScanning = false
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
        if captchaPhase.isBusy {
            captchaPhase = .idle
        }
        scanTask?.cancel()
        scanTask = nil
    }

    func resumeScanning() {
        guard isHuntingPaused, !isScanning, !isAccepting, !isPreparingLiveScan, !isCaptchaSolving else { return }
        isHuntingPaused = false
        prepareAndStart(resetSession: false)
    }

    private func beginScanLoop(resetSession: Bool = true) {
        guard !isScanning, !isAccepting else { return }

        isHuntingPaused = false
        localSchedulePauseTitle = nil
        localSchedulePauseLabel = nil
        localSchedulePauseDetail = nil
        if resetSession {
            feed = []
            scansCompleted = 0
            offersSeen = 0
            matchesFound = 0
            blocksSecured = 0
            seenOfferIDs = []
            matchedOfferIDs = []
            missedAlertOfferIDs = []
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
        } else {
            scanError = nil
            nextScanAt = nil
            scanDelayAfterRateLimit = nil
        }
        isScanning = true

        scanTask?.cancel()
        scanTask = Task { [weak self] in
            await self?.runScanLoop()
        }
    }

    func stopScanning() {
        isScanning = false
        isHuntingPaused = false
        isAccepting = false
        acceptingOfferID = nil
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
        localSnoozeUntil = nil
        localSchedulePauseTitle = nil
        localSchedulePauseLabel = nil
        localSchedulePauseDetail = nil
        if captchaPhase.isBusy {
            captchaPhase = .idle
        }
        scanTask?.cancel()
        scanTask = nil
    }

    private func haltScanning() {
        isScanning = false
        isHuntingPaused = false
        isAccepting = false
        acceptingOfferID = nil
        nextScanAt = nil
        scanDelayAfterRateLimit = nil
        localSchedulePauseTitle = nil
        localSchedulePauseLabel = nil
        localSchedulePauseDetail = nil
    }

    func dismissSecuredBlock() {
        securedBlock = nil
    }

    // MARK: - Scan loop

    private struct LocalScheduleGate {
        let title: String
        let label: String
        let detail: String
        let resumeAt: Date?
        let sleepSeconds: Double
    }

    private func runScanLoop() async {
        while !Task.isCancelled && isScanning {
            if let gate = localPauseGate(now: Date()) {
                localSchedulePauseTitle = gate.title
                localSchedulePauseLabel = gate.label
                localSchedulePauseDetail = gate.detail
                nextScanAt = gate.resumeAt
                do {
                    try await Task.sleep(for: .seconds(gate.sleepSeconds))
                } catch {
                    break
                }
                continue
            }
            clearLocalSchedulePause()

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

    private func localPauseGate(now: Date) -> LocalScheduleGate? {
        let calendar = Calendar.current
        if let snooze = localSnoozeUntil {
            if snooze > now {
                let time = snooze.formatted(date: .omitted, time: .shortened)
                return LocalScheduleGate(
                    title: "Snoozed",
                    label: "Snoozed",
                    detail: "Snoozed until \(time). Flexbot resumes automatically.",
                    resumeAt: snooze,
                    sleepSeconds: min(max(snooze.timeIntervalSince(now), 1), 60)
                )
            }
            localSnoozeUntil = nil
        }

        if schedule.isEnabled, let reason = schedule.pauseReason(at: now, calendar: calendar) {
            let next = schedule.nextAllowedStart(after: now, calendar: calendar)
            let title = reason.localizedCaseInsensitiveContains("quiet") ? "Quiet hours" : "Outside scan window"
            let detail: String
            let sleepSeconds: Double
            if let next {
                let time = next.formatted(date: .omitted, time: .shortened)
                detail = "\(reason) Resuming at \(time)."
                sleepSeconds = min(max(next.timeIntervalSince(now), 1), 60)
            } else {
                detail = reason
                sleepSeconds = 60
            }
            return LocalScheduleGate(
                title: title,
                label: "Scheduled",
                detail: detail,
                resumeAt: next,
                sleepSeconds: sleepSeconds
            )
        }
        return nil
    }

    private func clearLocalSchedulePause() {
        if localSchedulePauseTitle != nil { localSchedulePauseTitle = nil }
        if localSchedulePauseLabel != nil { localSchedulePauseLabel = nil }
        if localSchedulePauseDetail != nil { localSchedulePauseDetail = nil }
    }

    private func restartLocalScanLoopForSchedule() {
        guard isScanning else { return }
        scanTask?.cancel()
        scanTask = Task { [weak self] in
            await self?.runScanLoop()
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
                bumpLocalActivity(scans: 1)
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
                bumpLocalActivity(scans: 1)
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
                bumpLocalActivity(offersSeen: 1)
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
            recordLocalActivity(offer, outcome: desiredOutcome, reason: desiredReason, timestamp: now)
        } else {
            feed.insert(
                FeedItem(offer: offer, outcome: desiredOutcome, reason: desiredReason, timestamp: now),
                at: 0
            )
            if feed.count > 60 {
                feed.removeLast(feed.count - 60)
            }
            recordLocalActivity(offer, outcome: desiredOutcome, reason: desiredReason, timestamp: now)
        }

        guard desiredOutcome == .matched else { return false }

        if matchedOfferIDs.insert(offer.offerId).inserted {
            matchesFound += 1
            bumpLocalActivity(matches: 1)
            sendTelegramAlert(kind: .matched, offer: offer)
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
            recordLocalActivity(offer, outcome: .accepted, reason: "Accepted automatically", timestamp: acceptedAt)
            bumpLocalActivity(secured: 1, earnings: offer.pay, now: acceptedAt)
            sendTelegramAlert(kind: .accepted, offer: offer)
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
                recordLocalActivity(offer, outcome: .failed, reason: "CAPTCHA: \(message)", timestamp: Date())
                scanError = message
                sendTelegramMissedAlert(offer, reason: message)
                haltScanning()
                return
            }

            let message = FlexAPIError.friendlyMessage(for: error)
            updateFeedItem(offerId: offer.offerId) { item in
                item.outcome = .failed
                item.reason = "Accept failed: \(message)"
                item.timestamp = Date()
            }
            recordLocalActivity(offer, outcome: .failed, reason: "Accept failed: \(message)", timestamp: Date())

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
            sendTelegramMissedAlert(offer, reason: scanError ?? message)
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

    // MARK: - Telegram

    private struct TelegramActionOutcome {
        let toast: String
        let message: String
    }

    func setAppActive(_ active: Bool) {
        guard active != isAppActive else { return }
        isAppActive = active
        refreshTelegramPolling()
        refreshCloudWorkerPolling()
        refreshDigestPolling()
        if active, isCloudWorkerPaired {
            Task { [weak self] in
                guard let self else { return }
                await self.syncCloudWorkerConfig(includeSession: false, includeFilters: !self.demoMode)
            }
        }
    }

    func updateTelegramChatID(_ raw: String) -> String? {
        guard let chatID = TelegramChatID.normalized(raw) else {
            let message = "Enter your numeric Telegram chat ID, for example 123456789."
            telegramLastError = message
            return message
        }
        telegramChatID = chatID
        store.saveTelegramChatID(chatID)
        telegramLastError = nil
        telegramFeedback = "Chat ID saved. Send a test message to confirm."
        refreshTelegramPolling()
        syncCloudWorkerTelegramIfPaired()
        return nil
    }

    func clearTelegramLink() {
        telegramChatID = ""
        store.saveTelegramChatID(nil)
        telegramBotUsername = nil
        telegramLastVerifiedAt = nil
        telegramLastError = nil
        telegramPollingError = nil
        telegramFeedback = "Telegram disconnected."
        refreshTelegramPolling()
        syncCloudWorkerTelegramIfPaired()
    }

    func sendTelegramTestMessage() async {
        guard !telegramIsBusy else { return }
        guard let client = makeTelegramClient() else {
            telegramLastError = "Add your Telegram bot token through Flexbot's secure key entry first."
            return
        }
        guard !telegramChatID.isEmpty else {
            telegramLastError = "Link a chat ID before sending a test message."
            return
        }

        telegramIsBusy = true
        telegramLastError = nil
        telegramFeedback = nil
        defer { telegramIsBusy = false }

        do {
            if telegramBotUsername == nil {
                telegramBotUsername = try? await client.getMe()
            }
            try await client.sendMessage(
                chatID: telegramChatID,
                text: TelegramMessageFormatter.testMessageText(botUsername: telegramBotUsername),
                includeActions: true
            )
            telegramLastVerifiedAt = Date()
            telegramFeedback = "Test message sent. Check Telegram."
        } catch {
            telegramLastError = TelegramBotClient.friendlyMessage(for: error)
        }
    }

    func detectTelegramChatID() async {
        guard !telegramIsBusy else { return }
        if cloudWorkerHandlesTelegram {
            telegramFeedback = "Chat \(telegramChatID) is already linked."
            return
        }
        guard let client = makeTelegramClient() else {
            telegramLastError = "Add your Telegram bot token through Flexbot's secure key entry first."
            return
        }

        telegramIsBusy = true
        telegramLastError = nil
        telegramFeedback = nil
        isTelegramPollingSuspended = true
        let previous = telegramPollTask
        previous?.cancel()
        await previous?.value
        telegramPollTask = nil

        do {
            let updates = try await client.getUpdates(offset: nil, timeout: 0)
            if let latestChatID = updates.reversed().compactMap(\.chatID).first {
                telegramChatID = latestChatID
                store.saveTelegramChatID(latestChatID)
                if let maxID = updates.map(\.updateId).max() {
                    telegramLastUpdateID = max(telegramLastUpdateID, maxID)
                    store.saveTelegramLastUpdateID(telegramLastUpdateID)
                }
                if let username = try? await client.getMe(), !username.isEmpty {
                    telegramBotUsername = username
                }
                telegramFeedback = "Linked chat \(latestChatID). Send a test message to confirm."
                syncCloudWorkerTelegramIfPaired()
            } else if !telegramChatID.isEmpty {
                telegramFeedback = "Chat \(telegramChatID) is already linked."
            } else {
                telegramLastError = "No messages from your bot yet. Send /start to your bot in Telegram, then tap Detect again."
            }
        } catch is CancellationError {
            // Keep the current link state when the request was cancelled.
        } catch {
            telegramLastError = TelegramBotClient.friendlyMessage(for: error)
        }

        telegramIsBusy = false
        isTelegramPollingSuspended = false
        refreshTelegramPolling()
    }

    private func telegramToken() -> String? {
        guard let raw = ApiKeyManager.shared.get(key: TelegramBotClient.tokenKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        return raw
    }

    private func makeTelegramClient() -> TelegramBotClient? {
        guard let token = telegramToken() else { return nil }
        return TelegramBotClient(token: token)
    }

    private func sendTelegramAlert(kind: TelegramAlertKind, offer: BlockOffer, reason: String? = nil) {
        guard isTelegramConnected, let client = makeTelegramClient() else { return }
        let chatID = telegramChatID
        let text = TelegramMessageFormatter.alertText(kind: kind, offer: offer, reason: reason)
        Task { [weak self] in
            do {
                try await client.sendMessage(chatID: chatID, text: text, includeActions: true)
            } catch {
                guard !Task.isCancelled else { return }
                self?.telegramLastError = "Couldn't send alert: \(TelegramBotClient.friendlyMessage(for: error))"
            }
        }
    }

    private func sendTelegramMissedAlert(_ offer: BlockOffer, reason: String) {
        guard missedAlertOfferIDs.insert(offer.offerId).inserted else { return }
        sendTelegramAlert(kind: .missed, offer: offer, reason: reason)
    }

    private func refreshTelegramPolling() {
        let previous = telegramPollTask
        previous?.cancel()
        telegramPollTask = nil
        let defersToCloudWorker = cloudWorkerHandlesTelegram
        guard isAppActive, !isTelegramPollingSuspended, telegramToken() != nil, !defersToCloudWorker else { return }
        telegramPollTask = Task { [weak self] in
            _ = await previous?.value
            guard !Task.isCancelled, let self else { return }
            await self.runTelegramPollLoop()
        }
    }

    private func runTelegramPollLoop() async {
        guard let token = telegramToken() else { return }
        let client = TelegramBotClient(token: token)
        var retryDelay: TimeInterval = 5

        while !Task.isCancelled && isAppActive && !cloudWorkerHandlesTelegram {
            do {
                let offset = telegramLastUpdateID > 0 ? telegramLastUpdateID + 1 : nil
                let updates = try await client.getUpdates(offset: offset, timeout: 20)
                if Task.isCancelled || !isAppActive { break }
                telegramPollingError = nil
                retryDelay = 5

                for update in updates {
                    if Task.isCancelled || !isAppActive { break }
                    if update.updateId > telegramLastUpdateID {
                        telegramLastUpdateID = update.updateId
                        store.saveTelegramLastUpdateID(telegramLastUpdateID)
                    }
                    await handleTelegramUpdate(update, client: client)
                }
            } catch is CancellationError {
                break
            } catch {
                if Task.isCancelled || !isAppActive { break }
                if let telegramError = error as? TelegramError {
                    switch telegramError {
                    case .missingToken:
                        return
                    case .unauthorized:
                        telegramPollingError = telegramError.errorDescription
                        return
                    default:
                        break
                    }
                }
                telegramPollingError = TelegramBotClient.friendlyMessage(for: error)
                do {
                    try await Task.sleep(for: .seconds(retryDelay))
                } catch {
                    break
                }
                retryDelay = min(retryDelay * 2, 60)
            }
        }
    }

    private func handleTelegramUpdate(_ update: TelegramIncomingUpdate, client: TelegramBotClient) async {
        if telegramChatID.isEmpty {
            guard let text = update.messageText,
                  TelegramCommand.parse(text) == .start,
                  let chatID = update.chatID,
                  let normalized = TelegramChatID.normalized(chatID) else {
                return
            }
            telegramChatID = normalized
            store.saveTelegramChatID(normalized)
            telegramLastError = nil
            telegramFeedback = "Chat linked: \(normalized)."
            syncCloudWorkerTelegramIfPaired()
            if telegramBotUsername == nil {
                telegramBotUsername = try? await client.getMe()
            }
            await sendTelegramReply(
                chatID: normalized,
                text: TelegramMessageFormatter.startMessageText(botUsername: telegramBotUsername),
                client: client
            )
            return
        }

        guard let chatID = update.chatID, chatID == telegramChatID else { return }

        if let callbackID = update.callbackQueryID, let data = update.callbackData {
            await handleTelegramCallback(callbackID: callbackID, data: data, chatID: chatID, client: client)
            return
        }

        guard let text = update.messageText, let command = TelegramCommand.parse(text) else { return }
        await handleTelegramCommand(command, chatID: chatID, client: client)
    }

    private func handleTelegramCallback(
        callbackID: String,
        data: String,
        chatID: String,
        client: TelegramBotClient
    ) async {
        guard let action = TelegramInlineAction.parse(data) else {
            try? await client.answerCallbackQuery(id: callbackID)
            return
        }

        let outcome: TelegramActionOutcome
        switch action {
        case .pause:
            outcome = await telegramPauseOutcome()
        case .resume:
            outcome = await telegramResumeOutcome()
        case .snooze(let minutes):
            outcome = await telegramSnoozeOutcome(minutes: minutes)
        }

        do {
            try await client.answerCallbackQuery(id: callbackID, text: outcome.toast)
        } catch {
            telegramLastError = "Couldn't confirm the button in Telegram: \(TelegramBotClient.friendlyMessage(for: error))"
        }
        await sendTelegramReply(chatID: chatID, text: outcome.message, client: client)
    }

    private func handleTelegramCommand(_ command: TelegramCommand, chatID: String, client: TelegramBotClient) async {
        let reply: String
        var includeActions = false
        switch command {
        case .start:
            reply = TelegramMessageFormatter.startMessageText(botUsername: telegramBotUsername)
            includeActions = true
        case .status:
            reply = TelegramMessageFormatter.statusText(telegramWorkerSnapshot)
            includeActions = true
        case .filters:
            reply = TelegramMessageFormatter.filtersText(
                filters: filters,
                warehouseSummary: warehouseSelectionSummary
            )
        case .pause:
            reply = await telegramPauseOutcome().message
            includeActions = true
        case .resume:
            reply = await telegramResumeOutcome().message
            includeActions = true
        case .stop:
            reply = await telegramStopOutcome().message
            includeActions = true
        case .unknown:
            reply = TelegramMessageFormatter.helpText()
            includeActions = true
        }
        await sendTelegramReply(chatID: chatID, text: reply, client: client, includeActions: includeActions)
    }

    private func sendTelegramReply(
        chatID: String,
        text: String,
        client: TelegramBotClient,
        includeActions: Bool = false
    ) async {
        do {
            try await client.sendMessage(chatID: chatID, text: text, includeActions: includeActions)
        } catch {
            guard !Task.isCancelled else { return }
            telegramLastError = "Couldn't reply in Telegram: \(TelegramBotClient.friendlyMessage(for: error))"
        }
    }

    private func telegramPauseOutcome() async -> TelegramActionOutcome {
        if isCloudWorkerActive {
            if cloudWorkerIsBusy {
                return TelegramActionOutcome(
                    toast: "Worker busy",
                    message: "The cloud worker is busy right now. Try again in a moment."
                )
            }
            if let status = cloudWorkerStatus, status.isPaused {
                if status.kind == .secured {
                    return TelegramActionOutcome(
                        toast: "Block secured",
                        message: "The cloud worker secured a block. Send /resume to hunt again."
                    )
                }
                return TelegramActionOutcome(
                    toast: "Already paused",
                    message: "The cloud worker is already paused. Send /resume to continue."
                )
            }
            if isCloudWorkerOffline {
                return TelegramActionOutcome(
                    toast: "Worker offline",
                    message: "Flexbot can't reach the cloud worker right now. \(cloudWorkerOfflineMessage)"
                )
            }
            await setCloudWorkerPaused(true)
            if cloudWorkerStatus?.isPaused == true, cloudWorkerError == nil {
                return TelegramActionOutcome(
                    toast: "Paused",
                    message: "Paused. The cloud worker is not hunting. Send /resume to continue."
                )
            }
            return TelegramActionOutcome(
                toast: "Couldn't pause",
                message: "Couldn't pause the cloud worker: \(cloudWorkerError ?? "try again in a moment.")"
            )
        }
        if isAccepting {
            return TelegramActionOutcome(
                toast: "Securing a block",
                message: "Flexbot is securing a block right now. Try /pause again in a moment."
            )
        }
        if isCaptchaSolving {
            return TelegramActionOutcome(
                toast: "Verification running",
                message: "Flexbot is solving an Amazon verification right now. Try /pause again once the hunt is running."
            )
        }
        if isHuntingPaused {
            return TelegramActionOutcome(
                toast: "Already paused",
                message: "Flexbot is already paused. Send /resume to continue."
            )
        }
        guard isScanning else {
            return TelegramActionOutcome(
                toast: "Not hunting",
                message: "Flexbot isn't hunting right now. Send /resume to start."
            )
        }

        pauseHunting()
        return TelegramActionOutcome(
            toast: "Paused",
            message: "Paused. Flexbot is not hunting. Send /resume to continue."
        )
    }

    private func telegramResumeOutcome() async -> TelegramActionOutcome {
        if isCloudWorkerActive {
            if cloudWorkerIsBusy {
                return TelegramActionOutcome(
                    toast: "Worker busy",
                    message: "The cloud worker is busy right now. Try again in a moment."
                )
            }
            if cloudWorkerStatus?.isScanning == true {
                return TelegramActionOutcome(
                    toast: "Already hunting",
                    message: "The cloud worker is already hunting blocks."
                )
            }
            if isCloudWorkerOffline {
                return TelegramActionOutcome(
                    toast: "Worker offline",
                    message: "Flexbot can't reach the cloud worker right now. \(cloudWorkerOfflineMessage)"
                )
            }
            await setCloudWorkerPaused(false)
            if cloudWorkerStatus?.isScanning == true {
                return TelegramActionOutcome(
                    toast: "Hunting",
                    message: "Hunting resumed. The cloud worker is watching for blocks that match your filters."
                )
            }
            if let error = cloudWorkerError, !error.isEmpty {
                return TelegramActionOutcome(
                    toast: "Couldn't resume",
                    message: "Couldn't resume the cloud worker: \(error)"
                )
            }
            if let message = cloudWorkerStatus?.message, !message.isEmpty {
                return TelegramActionOutcome(
                    toast: "Couldn't start",
                    message: "Cloud worker couldn't start hunting: \(message)"
                )
            }
            return TelegramActionOutcome(
                toast: "Starting",
                message: "The cloud worker is starting the hunt."
            )
        }
        if isScanning {
            return TelegramActionOutcome(toast: "Already hunting", message: "Flexbot is already hunting blocks.")
        }
        if isCaptchaSolving {
            return TelegramActionOutcome(
                toast: "Verification running",
                message: "Flexbot is solving an Amazon verification. Hunting will resume when it finishes."
            )
        }
        if !demoMode && !isConnected {
            return TelegramActionOutcome(
                toast: "Not connected",
                message: "Flexbot isn't connected to Amazon Flex. Connect in Settings first, or switch on Demo Mode."
            )
        }

        let wasPaused = isHuntingPaused
        if wasPaused {
            resumeScanning()
        } else {
            startScanning()
        }

        if isScanning {
            return TelegramActionOutcome(
                toast: "Hunting",
                message: wasPaused
                    ? "Hunting resumed. Flexbot is watching for blocks that match your filters."
                    : "Hunting started. Flexbot is watching for blocks that match your filters."
            )
        }
        if isPreparingLiveScan {
            return TelegramActionOutcome(
                toast: "Starting",
                message: "Starting the hunt. Flexbot is loading your warehouses first."
            )
        }
        if let scanError {
            return TelegramActionOutcome(toast: "Couldn't start", message: "Couldn't start hunting: \(scanError)")
        }
        return TelegramActionOutcome(toast: "Starting", message: "Hunting is starting.")
    }

    private func telegramSnoozeOutcome(minutes: Int) async -> TelegramActionOutcome {
        if isCloudWorkerActive {
            if cloudWorkerIsBusy {
                return TelegramActionOutcome(
                    toast: "Worker busy",
                    message: "The cloud worker is busy right now. Try again in a moment."
                )
            }
            if isCloudWorkerOffline {
                return TelegramActionOutcome(
                    toast: "Worker offline",
                    message: "Flexbot can't reach the cloud worker right now. \(cloudWorkerOfflineMessage)"
                )
            }
            await snoozeCloudWorker(minutes: minutes)
            if cloudWorkerError == nil, let until = cloudWorkerStatus?.snoozeUntil {
                let time = until.formatted(date: .omitted, time: .shortened)
                return TelegramActionOutcome(
                    toast: "Snoozed \(minutes)m",
                    message: "Snoozed for \(minutes) minutes. The cloud worker resumes at \(time)."
                )
            }
            return TelegramActionOutcome(
                toast: "Couldn't snooze",
                message: "Couldn't snooze the cloud worker: \(cloudWorkerError ?? "try again in a moment.")"
            )
        }

        await snooze(minutes: minutes)
        guard let until = localSnoozeUntil, until > Date() else {
            return TelegramActionOutcome(
                toast: "Snooze failed",
                message: "Flexbot couldn't snooze right now. Try again."
            )
        }
        let time = until.formatted(date: .omitted, time: .shortened)
        return TelegramActionOutcome(
            toast: "Snoozed \(minutes)m",
            message: "Snoozed for \(minutes) minutes. Flexbot resumes at \(time)."
        )
    }

    // MARK: - Schedule, snooze and digest

    private func scheduleDidChange() {
        if isScanning {
            restartLocalScanLoopForSchedule()
        }
        if isCloudWorkerPaired {
            scheduleCloudWorkerSync()
        }
        if isAppActive {
            Task { [weak self] in
                guard let self else { return }
                await self.sendDailyDigestIfDue()
                await self.sendWeeklySummaryIfDue()
            }
        }
    }

    func snooze(minutes: Int) async {
        guard minutes > 0 else { return }
        if isCloudWorkerActive {
            await snoozeCloudWorker(minutes: minutes)
            return
        }
        localSnoozeUntil = Date().addingTimeInterval(Double(minutes) * 60)
        if isScanning {
            restartLocalScanLoopForSchedule()
        }
    }

    func cancelSnooze() async {
        if isCloudWorkerActive {
            await setCloudWorkerPaused(false)
        } else {
            localSnoozeUntil = nil
            if isScanning {
                restartLocalScanLoopForSchedule()
            }
        }
    }

    private func snoozeCloudWorker(minutes: Int) async {
        guard isCloudWorkerPaired, !cloudWorkerIsBusy, let client = cloudWorkerClient() else { return }
        cloudWorkerIsBusy = true
        cloudWorkerError = nil
        cloudWorkerFeedback = nil
        let previous = cloudWorkerStatus
        let until = Date().addingTimeInterval(Double(minutes) * 60)

        if var optimistic = previous {
            optimistic.isPaused = false
            optimistic.state = CloudWorkerKind.snoozed.rawValue
            optimistic.isScanning = false
            optimistic.snoozeUntil = until
            optimistic.message = "Snoozed until \(until.formatted(date: .omitted, time: .shortened))."
            cloudWorkerStatus = optimistic
        }

        do {
            let status = try await client.snooze(minutes: minutes)
            guard isCloudWorkerPaired else {
                cloudWorkerIsBusy = false
                return
            }
            cloudWorkerStatus = status
            cloudWorkerLastContactAt = Date()
            cloudWorkerError = nil
            cloudWorkerFeedback = "Cloud worker snoozed for \(minutes) minutes."
        } catch {
            cloudWorkerStatus = previous
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
        cloudWorkerIsBusy = false
    }

    private func refreshDigestPolling() {
        digestTask?.cancel()
        digestTask = nil
        guard isAppActive else { return }
        digestTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled && self.isAppActive {
                await self.sendDailyDigestIfDue()
                await self.sendWeeklySummaryIfDue()
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    break
                }
            }
        }
    }

    private func sendDailyDigestIfDue() async {
        guard !isCloudWorkerPaired,
              schedule.dailyDigestEnabled,
              isTelegramConnected,
              let client = makeTelegramClient() else {
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let minute = (calendar.component(.hour, from: now) * 60) + calendar.component(.minute, from: now)
        guard minute >= schedule.dailyDigestMinutes else { return }
        let key = ActivitySummaryCalculator.dayKey(for: now, calendar: calendar)
        guard lastDigestDayKey != key else { return }
        let stats = localActivityDays[key] ?? ActivityDayStats()
        let text = TelegramMessageFormatter.dailyDigestText(date: now, stats: stats)
        do {
            try await client.sendMessage(chatID: telegramChatID, text: text, includeActions: false)
            lastDigestDayKey = key
            store.saveLastDigestDayKey(key)
        } catch {
            // Retry on the next minute tick while the app stays active.
        }
    }

    private func sendWeeklySummaryIfDue() async {
        guard !isCloudWorkerPaired,
              let weekly = schedule.weeklySummary,
              isTelegramConnected,
              let client = makeTelegramClient() else {
            return
        }
        let now = Date()
        let calendar = Calendar.current
        guard let week = WeeklySummaryCalculator.weekInterval(containing: now, calendar: calendar),
              let scheduledDate = WeeklySummaryCalculator.scheduledDate(
                  for: weekly,
                  inWeek: week,
                  calendar: calendar
              ),
              now >= scheduledDate else {
            return
        }
        let weekKey = WeeklySummaryCalculator.weekKey(for: week, calendar: calendar)
        if let last = lastWeeklySummaryWeekKey, last >= weekKey {
            return
        }
        guard let data = WeeklySummaryCalculator.data(
            now: now,
            localDays: localActivityDays,
            workerDays: workerActivityDays,
            goal: weeklyEarningsGoal,
            records: activityRecords,
            calendar: calendar
        ) else {
            return
        }
        let text = TelegramMessageFormatter.weeklySummaryText(data)
        do {
            try await client.sendMessage(chatID: telegramChatID, text: text, includeActions: false)
            updateLastWeeklySummaryWeekKey(weekKey)
        } catch {
            // Retry on the next minute tick while the app stays active.
        }
    }

    private func updateLastWeeklySummaryWeekKey(_ key: String?) {
        guard let key, !key.isEmpty else { return }
        if let last = lastWeeklySummaryWeekKey, last >= key {
            return
        }
        lastWeeklySummaryWeekKey = key
        store.saveLastWeeklySummaryWeekKey(key)
    }

    private func telegramStopOutcome() async -> TelegramActionOutcome {
        if isCloudWorkerActive {
            if cloudWorkerIsBusy {
                return TelegramActionOutcome(
                    toast: "Worker busy",
                    message: "The cloud worker is busy right now. Try again in a moment."
                )
            }
            if isCloudWorkerOffline {
                return TelegramActionOutcome(
                    toast: "Worker offline",
                    message: "Flexbot can't reach the cloud worker right now. \(cloudWorkerOfflineMessage)"
                )
            }
            await setCloudWorkerPaused(true)
            if cloudWorkerStatus?.isPaused == true, cloudWorkerError == nil {
                return TelegramActionOutcome(
                    toast: "Stopped",
                    message: "Stopped. The cloud worker is paused. Send /resume to hunt again."
                )
            }
            return TelegramActionOutcome(
                toast: "Already stopped",
                message: "The cloud worker is already stopped. Send /resume to start hunting."
            )
        }
        if isAccepting {
            return TelegramActionOutcome(
                toast: "Securing a block",
                message: "Flexbot is securing a block right now. Try /stop again in a moment."
            )
        }
        if isScanning || isHuntingPaused {
            stopScanning()
            return TelegramActionOutcome(
                toast: "Stopped",
                message: "Stopped. Flexbot is idle. Send /resume to hunt again."
            )
        }
        if captchaPhase.isPaused {
            return TelegramActionOutcome(
                toast: "Verification paused",
                message: "Flexbot is paused on Amazon verification. Open Settings to retry, or send /resume to start a fresh hunt."
            )
        }
        return TelegramActionOutcome(
            toast: "Already stopped",
            message: "Flexbot is already stopped. Send /resume to start hunting."
        )
    }

    // MARK: - Cloud worker

    func connectCloudWorker(_ rawURL: String) async {
        guard !cloudWorkerIsBusy else { return }
        cloudWorkerError = nil
        cloudWorkerFeedback = nil

        guard let url = CloudWorkerURL.normalized(rawURL) else {
            cloudWorkerError = CloudWorkerError.invalidURL.errorDescription
            return
        }
        guard accountSession != nil else {
            cloudWorkerError = CloudWorkerError.missingSession.errorDescription
            return
        }

        cloudWorkerIsBusy = true
        defer { cloudWorkerIsBusy = false }

        if demoMode, isConnected {
            setDemoMode(false)
        }
        if liveWarehouses.isEmpty {
            await refreshWarehouses()
        }
        guard !liveWarehouses.isEmpty, let session = accountSession else {
            cloudWorkerError = warehouseLoadError ?? CloudWorkerError.missingWarehouses.errorDescription
            return
        }

        let token = CloudWorkerToken.generate()
        let client = CloudWorkerClient(baseURL: url, token: token)
        let payload = CloudWorkerPairRequest(
            token: token,
            session: session,
            filters: filters,
            warehouses: liveWarehouses,
            telegram: telegramConfigForWorker(),
            schedule: schedule,
            weeklyGoal: weeklyEarningsGoal,
            weekStartWeekday: Calendar.current.firstWeekday,
            lastWeeklySummaryWeekKey: lastWeeklySummaryWeekKey,
            telegramOffset: telegramLastUpdateID,
            timezoneOffsetMinutes: TimeZone.current.secondsFromGMT() / 60,
            intervalSeconds: Int(scanInterval)
        )

        do {
            let status = try await client.pair(payload)
            if isScanning || isHuntingPaused {
                stopScanning()
            }
            cloudWorkerURL = url.absoluteString
            cloudWorkerToken = token
            store.saveCloudWorkerURL(url.absoluteString)
            store.saveCloudWorkerToken(token)
            cloudWorkerStatus = status
            cloudWorkerLastContactAt = Date()
            cloudWorkerError = nil
            cloudWorkerFeedback = "Cloud worker paired. It keeps scanning when Flexbot is closed."
            refreshCloudWorkerPolling()
            refreshTelegramPolling()
        } catch {
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
    }

    func disconnectCloudWorker() async {
        guard !cloudWorkerIsBusy else { return }
        cloudWorkerIsBusy = true
        cloudWorkerError = nil
        cloudWorkerFeedback = nil

        let client = cloudWorkerClient()
        let wasPaired = isCloudWorkerPaired
        clearCloudWorkerLocalState()

        if let client {
            do {
                _ = try await client.unpair()
                cloudWorkerFeedback = "Cloud worker disconnected."
            } catch {
                cloudWorkerFeedback = wasPaired
                    ? "Disconnected on this phone. The worker couldn't be reached to stop scanning."
                    : "Cloud worker disconnected."
            }
        } else {
            cloudWorkerFeedback = "Cloud worker disconnected."
        }
        cloudWorkerIsBusy = false
    }

    func setCloudWorkerPaused(_ paused: Bool) async {
        guard isCloudWorkerPaired, !cloudWorkerIsBusy else { return }
        guard let client = cloudWorkerClient() else { return }

        cloudWorkerIsBusy = true
        cloudWorkerError = nil
        cloudWorkerFeedback = nil
        let previous = cloudWorkerStatus

        if var optimistic = previous {
            optimistic.isPaused = paused
            if paused {
                if optimistic.kind != .secured {
                    optimistic.state = CloudWorkerKind.paused.rawValue
                }
                optimistic.isScanning = false
                optimistic.message = nil
            } else {
                optimistic.state = CloudWorkerKind.hunting.rawValue
                optimistic.isScanning = true
                optimistic.message = nil
            }
            cloudWorkerStatus = optimistic
        }

        do {
            let status = try await client.setPaused(paused)
            guard isCloudWorkerPaired else {
                cloudWorkerIsBusy = false
                return
            }
            cloudWorkerStatus = status
            cloudWorkerLastContactAt = Date()
            cloudWorkerError = nil
            cloudWorkerFeedback = paused ? "Cloud worker paused." : "Cloud worker resumed."
        } catch {
            cloudWorkerStatus = previous
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
        cloudWorkerIsBusy = false
    }

    func refreshCloudWorkerNow() async {
        await fetchCloudWorkerStatusOnce()
        guard isCloudWorkerPaired, cloudWorkerError == nil else { return }
        cloudWorkerFeedback = "Cloud worker is online."
        await syncCloudWorkerConfig(includeSession: false, includeFilters: !demoMode)
    }

    private func cloudWorkerClient() -> CloudWorkerClient? {
        guard isCloudWorkerPaired,
              let baseURL = CloudWorkerURL.normalized(cloudWorkerURL),
              let token = cloudWorkerToken else {
            return nil
        }
        return CloudWorkerClient(baseURL: baseURL, token: token)
    }

    private func telegramConfigForWorker() -> CloudWorkerTelegramConfig? {
        guard let token = telegramToken(), !telegramChatID.isEmpty else { return nil }
        return CloudWorkerTelegramConfig(botToken: token, chatID: telegramChatID)
    }

    private func syncCloudWorkerTelegramIfPaired() {
        guard isCloudWorkerPaired else { return }
        Task { [weak self] in
            guard let self else { return }
            await self.syncCloudWorkerConfig(includeSession: false, includeFilters: false)
        }
    }

    private func scheduleCloudWorkerSync() {
        guard isCloudWorkerPaired else { return }
        cloudWorkerSyncTask?.cancel()
        cloudWorkerSyncTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(350))
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            await self.syncCloudWorkerConfig(includeSession: false, includeFilters: !self.demoMode)
        }
    }

    private func syncCloudWorkerConfig(includeSession: Bool, includeFilters: Bool) async {
        guard isCloudWorkerPaired, let client = cloudWorkerClient() else { return }
        let update = CloudWorkerConfigUpdate(
            filters: includeFilters ? filters : nil,
            warehouses: includeFilters ? liveWarehouses : nil,
            session: includeSession ? accountSession : nil,
            telegram: telegramConfigForWorker(),
            timezoneOffsetMinutes: TimeZone.current.secondsFromGMT() / 60,
            intervalSeconds: Int(scanInterval),
            schedule: schedule,
            weeklyGoal: weeklyEarningsGoal,
            weekStartWeekday: Calendar.current.firstWeekday,
            lastWeeklySummaryWeekKey: lastWeeklySummaryWeekKey
        )
        do {
            let status = try await client.updateConfig(update)
            guard isCloudWorkerPaired else { return }
            applyCloudWorkerStatus(status)
        } catch is CancellationError {
            // Cancelled by a newer sync.
        } catch {
            if Task.isCancelled { return }
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
    }

    private func refreshCloudWorkerPolling() {
        let previous = cloudWorkerPollTask
        previous?.cancel()
        cloudWorkerPollTask = nil
        guard isAppActive, isCloudWorkerPaired else { return }
        cloudWorkerPollTask = Task { [weak self] in
            _ = await previous?.value
            guard !Task.isCancelled, let self else { return }
            await self.runCloudWorkerPollLoop()
        }
    }

    private func runCloudWorkerPollLoop() async {
        while !Task.isCancelled && isAppActive && isCloudWorkerPaired {
            await fetchCloudWorkerStatusOnce()
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                break
            }
        }
    }

    private func fetchCloudWorkerStatusOnce() async {
        guard let client = cloudWorkerClient() else { return }
        do {
            let status = try await client.fetchStatus()
            guard isCloudWorkerPaired else { return }
            applyCloudWorkerStatus(status)
        } catch is CancellationError {
            // Ignore cancelled status requests.
        } catch {
            if Task.isCancelled { return }
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
    }

    private func applyCloudWorkerStatus(_ status: CloudWorkerStatus) {
        cloudWorkerStatus = status
        cloudWorkerLastContactAt = Date()
        cloudWorkerError = nil
        if let dailyStats = status.dailyStats {
            workerActivityDays = dailyStats
        }
        if let key = status.lastWeeklySummaryWeekKey {
            updateLastWeeklySummaryWeekKey(key)
        }
        if let accepted = status.lastAccepted {
            mergeCloudWorkerAccepted(accepted)
        }
        if let revision = status.activityRevision {
            if syncedWorkerActivityRevision != revision {
                requestWorkerActivitySync(force: true)
            }
        } else if syncedWorkerActivityRevision == nil {
            requestWorkerActivitySync(force: true)
        }
        if needsWorkerActivityClear {
            requestWorkerActivitySync(force: true)
        }
    }

    private func mergeCloudWorkerAccepted(_ accepted: CloudWorkerAcceptedBlock) {
        guard !acceptedBlocks.contains(where: { $0.offer.offerId == accepted.offer.offerId }) else {
            return
        }
        let block = AcceptedBlock(offer: accepted.offer, acceptedAt: accepted.acceptedAt)
        acceptedBlocks.insert(block, at: 0)
        if acceptedBlocks.count > 100 {
            acceptedBlocks.removeLast(acceptedBlocks.count - 100)
        }
    }

    private func clearCloudWorkerLocalState() {
        cloudWorkerPollTask?.cancel()
        cloudWorkerPollTask = nil
        cloudWorkerSyncTask?.cancel()
        cloudWorkerSyncTask = nil
        cloudWorkerURL = ""
        cloudWorkerToken = nil
        cloudWorkerStatus = nil
        cloudWorkerLastContactAt = nil
        cloudWorkerError = nil
        syncedWorkerActivityRevision = nil
        needsWorkerActivityClear = false
        pendingForcedActivitySync = false
        isSyncingWorkerActivity = false
        store.saveCloudWorkerURL(nil)
        store.clearCloudWorkerToken()
        refreshTelegramPolling()
    }

    private func unpairCloudWorkerAfterDisconnect() {
        guard isCloudWorkerPaired else { return }
        let client = cloudWorkerClient()
        clearCloudWorkerLocalState()
        if let client {
            Task { _ = try? await client.unpair() }
        }
    }

    // MARK: - Activity and earnings

    var todayActivitySummary: ActivitySummary {
        ActivitySummaryCalculator.todaySummary(
            localDays: localActivityDays,
            workerDays: workerActivityDays
        )
    }

    var weekActivitySummary: ActivitySummary {
        ActivitySummaryCalculator.weekSummary(
            localDays: localActivityDays,
            workerDays: workerActivityDays
        )
    }

    var weeklyEarningsGoalProgress: WeeklyEarningsGoalProgress? {
        guard let weeklyEarningsGoal, weeklyEarningsGoal > 0 else { return nil }
        return WeeklyEarningsGoalProgress(
            goal: weeklyEarningsGoal,
            earned: weekActivitySummary.earnings
        )
    }

    func setWeeklyEarningsGoal(_ amount: Double) {
        let rounded = (amount * 100).rounded() / 100
        guard rounded.isFinite, rounded > 0 else {
            clearWeeklyEarningsGoal()
            return
        }
        weeklyEarningsGoal = rounded
        if isCloudWorkerPaired {
            scheduleCloudWorkerSync()
        }
    }

    func clearWeeklyEarningsGoal() {
        weeklyEarningsGoal = nil
        if isCloudWorkerPaired {
            scheduleCloudWorkerSync()
        }
    }

    // MARK: - Logbook

    func blockLogEntry(for offerId: String) -> BlockLogEntry? {
        blockLogEntries[offerId]
    }

    func saveBlockLogEntry(offerId: String, miles: Double, expenses: Double) {
        let safeMiles = (max(0, miles) * 100).rounded() / 100
        let safeExpenses = (max(0, expenses) * 100).rounded() / 100
        guard safeMiles.isFinite, safeExpenses.isFinite else { return }
        var entries = blockLogEntries
        if safeMiles == 0 && safeExpenses == 0 {
            entries.removeValue(forKey: offerId)
        } else {
            entries[offerId] = BlockLogEntry(
                offerId: offerId,
                miles: safeMiles,
                expenses: safeExpenses
            )
        }
        blockLogEntries = entries
    }

    func clearBlockLogEntry(offerId: String) {
        var entries = blockLogEntries
        entries.removeValue(forKey: offerId)
        blockLogEntries = entries
    }

    func estimatedNetEarnings(for offer: BlockOffer) -> Double {
        LogbookCalculator.netEarnings(for: offer, entry: blockLogEntries[offer.offerId])
    }

    var hasAnyActivityHistory: Bool {
        !activityRecords.isEmpty
            || !localActivityDays.isEmpty
            || !workerActivityDays.isEmpty
            || !acceptedBlocks.isEmpty
    }

    func filteredActivityRecords(date: ActivityDateFilter, outcome: OfferOutcome?) -> [ActivityRecord] {
        ActivityFilter.filter(activityRecords, date: date, outcome: outcome)
    }

    func refreshActivityFromWorker() async {
        guard isCloudWorkerPaired else { return }
        await fetchCloudWorkerStatusOnce()
        if cloudWorkerError == nil {
            requestWorkerActivitySync(force: true)
        }
    }

    func clearActivityHistory() async {
        activityRecords = []
        localActivityDays = [:]
        workerActivityDays = [:]
        acceptedBlocks = []
        securedBlock = nil
        blocksSecured = 0
        syncedWorkerActivityRevision = nil

        guard let client = cloudWorkerClient() else { return }
        do {
            let status = try await client.clearActivity()
            guard isCloudWorkerPaired else { return }
            needsWorkerActivityClear = false
            cloudWorkerError = nil
            cloudWorkerFeedback = "History cleared on this phone and the cloud worker."
            syncedWorkerActivityRevision = status.activityRevision
            applyCloudWorkerStatus(status)
        } catch {
            needsWorkerActivityClear = true
            cloudWorkerError = CloudWorkerError.friendlyMessage(for: error)
        }
    }

    private func requestWorkerActivitySync(force: Bool = false) {
        guard isCloudWorkerPaired else { return }
        if force {
            pendingForcedActivitySync = true
        }
        guard !isSyncingWorkerActivity else { return }
        isSyncingWorkerActivity = true
        Task { [weak self] in
            guard let self else { return }
            repeat {
                self.pendingForcedActivitySync = false
                await self.syncWorkerActivityHistory()
            } while self.pendingForcedActivitySync && self.isCloudWorkerPaired && !Task.isCancelled
            self.isSyncingWorkerActivity = false
        }
    }

    private func syncWorkerActivityHistory() async {
        guard isCloudWorkerPaired, let client = cloudWorkerClient() else { return }

        if needsWorkerActivityClear {
            do {
                let status = try await client.clearActivity()
                guard isCloudWorkerPaired else { return }
                needsWorkerActivityClear = false
                syncedWorkerActivityRevision = status.activityRevision
                applyCloudWorkerStatus(status)
            } catch {
                return
            }
        }

        do {
            let response = try await client.fetchActivity()
            guard isCloudWorkerPaired, response.ok else { return }
            let remote = response.records ?? []
            let local = activityRecords.filter { !$0.isFromWorker }
            let merged = (remote + local).sorted { $0.timestamp > $1.timestamp }
            activityRecords = Array(merged.prefix(1000))
            if let revision = response.revision {
                syncedWorkerActivityRevision = revision
            }
        } catch {
            // Keep cached history; the status poll will retry when the worker is reachable.
        }
    }

    private func recordLocalActivity(
        _ offer: BlockOffer,
        outcome: OfferOutcome,
        reason: String,
        timestamp: Date
    ) {
        let id = ActivityRecord.deviceID(offerId: offer.offerId)
        if let index = activityRecords.firstIndex(where: { $0.id == id }) {
            if activityRecords[index].outcome == outcome && activityRecords[index].reason == reason {
                return
            }
            activityRecords.remove(at: index)
        }
        let record = ActivityRecord(
            id: id,
            offer: offer,
            outcome: outcome,
            reason: reason,
            timestamp: timestamp
        )
        activityRecords.insert(record, at: 0)
        if activityRecords.count > 1000 {
            activityRecords.removeLast(activityRecords.count - 1000)
        }
    }

    private func bumpLocalActivity(
        scans: Int = 0,
        offersSeen: Int = 0,
        matches: Int = 0,
        secured: Int = 0,
        earnings: Double = 0,
        now: Date = Date()
    ) {
        guard scans != 0 || offersSeen != 0 || matches != 0 || secured != 0 || earnings != 0 else {
            return
        }
        var days = localActivityDays
        let key = ActivitySummaryCalculator.dayKey(for: now)
        var stats = days[key] ?? ActivityDayStats()
        stats.scans += scans
        stats.offersSeen += offersSeen
        stats.matches += matches
        stats.secured += secured
        stats.earnings += earnings
        days[key] = stats
        let calendar = Calendar.current
        if let cutoffDate = calendar.date(byAdding: .day, value: -60, to: now) {
            let cutoff = ActivitySummaryCalculator.dayKey(for: cutoffDate, calendar: calendar)
            for existing in days.keys where existing < cutoff {
                days.removeValue(forKey: existing)
            }
        }
        localActivityDays = days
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
        if isScanning || isHuntingPaused {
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
        if !enabled {
            scheduleCloudWorkerSync()
        }
    }

    func completeAmazonSignIn(_ result: AmazonSignInResult) async throws {
        let session = try await authService.completeSignIn(
            registrationToken: result.registrationToken,
            cookieHeader: result.cookieHeader
        )

        if isScanning || isHuntingPaused {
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

        if isCloudWorkerPaired {
            await syncCloudWorkerConfig(includeSession: true, includeFilters: !demoMode)
            await fetchCloudWorkerStatusOnce()
            refreshCloudWorkerPolling()
        }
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
        if isScanning || isHuntingPaused {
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
        unpairCloudWorkerAfterDisconnect()
    }
}

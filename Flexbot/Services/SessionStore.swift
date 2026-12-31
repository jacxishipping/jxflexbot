//
//  SessionStore.swift
//  Flexbot
//

import Foundation
import Security

/// Persists the account session in Keychain and driver preferences in UserDefaults.
struct SessionStore {
    private let defaults: UserDefaults
    private let keychainService: String

    init(
        defaults: UserDefaults = .standard,
        keychainService: String = "com.organizationName.Flexbot.session"
    ) {
        self.defaults = defaults
        self.keychainService = keychainService
    }

    private enum DefaultsKey {
        static let filters = "flexbot.filters"
        static let acceptedBlocks = "flexbot.acceptedBlocks"
        static let liveWarehouses = "flexbot.liveWarehouses"
        static let demoMode = "flexbot.demoMode"
        static let captchaSolverBaseURL = "flexbot.captchaSolver.baseURL"
        static let captchaStats = "flexbot.captcha.stats"
        static let telegramChatID = "flexbot.telegram.chatID"
        static let telegramLastUpdateID = "flexbot.telegram.lastUpdateID"
        static let cloudWorkerURL = "flexbot.cloudWorker.url"
        static let activityRecords = "flexbot.activity.records"
        static let localActivityDays = "flexbot.activity.localDays"
        static let workerActivityDays = "flexbot.activity.workerDays"
        static let schedule = "flexbot.schedule"
        static let localSnoozeUntil = "flexbot.schedule.localSnoozeUntil"
        static let lastDigestDayKey = "flexbot.schedule.lastDigestDayKey"
        static let weeklyEarningsGoal = "flexbot.activity.weeklyGoal"
        static let logbookEntries = "flexbot.logbook.entries"
        static let lastWeeklySummaryWeekKey = "flexbot.schedule.lastWeeklySummaryWeekKey"
    }

    private var sessionAccount: String { "account-session" }
    private var workerTokenAccount: String { "cloud-worker-token" }

    // MARK: - Keychain session

    func loadSession() -> AccountSession? {
        var query = keychainBaseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let session = try? JSONDecoder().decode(AccountSession.self, from: data) else {
            return nil
        }
        return session
    }

    @discardableResult
    func saveSession(_ session: AccountSession) -> Bool {
        guard let data = try? JSONEncoder().encode(session) else { return false }

        let deleteQuery = keychainBaseQuery
        SecItemDelete(deleteQuery as CFDictionary)

        var addQuery = keychainBaseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    func clearSession() {
        let query = keychainBaseQuery
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Cloud worker pairing token

    func loadCloudWorkerToken() -> String? {
        let query = keychainQuery(account: workerTokenAccount)
        var queryWithReturn = query
        queryWithReturn[kSecReturnData as String] = true
        queryWithReturn[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(queryWithReturn as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8) else {
            return nil
        }
        return token
    }

    @discardableResult
    func saveCloudWorkerToken(_ token: String) -> Bool {
        guard let data = token.data(using: .utf8) else { return false }
        SecItemDelete(keychainQuery(account: workerTokenAccount) as CFDictionary)

        var addQuery = keychainQuery(account: workerTokenAccount)
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }

    func clearCloudWorkerToken() {
        SecItemDelete(keychainQuery(account: workerTokenAccount) as CFDictionary)
    }

    private var keychainBaseQuery: [String: Any] {
        keychainQuery(account: sessionAccount)
    }

    private func keychainQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
    }

    // MARK: - Driver preferences

    func loadFilters() -> BlockFilters {
        guard let data = defaults.data(forKey: DefaultsKey.filters),
              let filters = try? JSONDecoder().decode(BlockFilters.self, from: data) else {
            return .default
        }
        return filters.clamped()
    }

    func saveFilters(_ filters: BlockFilters) {
        guard let data = try? JSONEncoder().encode(filters) else { return }
        defaults.set(data, forKey: DefaultsKey.filters)
    }

    func loadAcceptedBlocks() -> [AcceptedBlock] {
        guard let data = defaults.data(forKey: DefaultsKey.acceptedBlocks),
              let blocks = try? JSONDecoder().decode([AcceptedBlock].self, from: data) else {
            return []
        }
        return blocks
    }

    func saveAcceptedBlocks(_ blocks: [AcceptedBlock]) {
        guard let data = try? JSONEncoder().encode(blocks) else { return }
        defaults.set(data, forKey: DefaultsKey.acceptedBlocks)
    }

    func loadLiveWarehouses() -> [Warehouse] {
        guard let data = defaults.data(forKey: DefaultsKey.liveWarehouses),
              let warehouses = try? JSONDecoder().decode([Warehouse].self, from: data) else {
            return []
        }
        return warehouses
    }

    func saveLiveWarehouses(_ warehouses: [Warehouse]) {
        guard let data = try? JSONEncoder().encode(warehouses) else { return }
        defaults.set(data, forKey: DefaultsKey.liveWarehouses)
    }

    func loadDemoMode() -> Bool? {
        guard defaults.object(forKey: DefaultsKey.demoMode) != nil else { return nil }
        return defaults.bool(forKey: DefaultsKey.demoMode)
    }

    func saveDemoMode(_ isDemo: Bool) {
        defaults.set(isDemo, forKey: DefaultsKey.demoMode)
    }

    // MARK: - CAPTCHA solver

    func loadCaptchaSolverBaseURL() -> String? {
        defaults.string(forKey: DefaultsKey.captchaSolverBaseURL)
    }

    func saveCaptchaSolverBaseURL(_ value: String) {
        defaults.set(value, forKey: DefaultsKey.captchaSolverBaseURL)
    }

    func loadCaptchaStats() -> CaptchaSolverStats {
        guard let data = defaults.data(forKey: DefaultsKey.captchaStats),
              let stats = try? JSONDecoder().decode(CaptchaSolverStats.self, from: data) else {
            return CaptchaSolverStats()
        }
        return stats
    }

    func saveCaptchaStats(_ stats: CaptchaSolverStats) {
        guard let data = try? JSONEncoder().encode(stats) else { return }
        defaults.set(data, forKey: DefaultsKey.captchaStats)
    }

    // MARK: - Telegram

    func loadTelegramChatID() -> String? {
        defaults.string(forKey: DefaultsKey.telegramChatID)
    }

    func saveTelegramChatID(_ value: String?) {
        if let value, !value.isEmpty {
            defaults.set(value, forKey: DefaultsKey.telegramChatID)
        } else {
            defaults.removeObject(forKey: DefaultsKey.telegramChatID)
        }
    }

    func loadTelegramLastUpdateID() -> Int {
        defaults.integer(forKey: DefaultsKey.telegramLastUpdateID)
    }

    func saveTelegramLastUpdateID(_ id: Int) {
        defaults.set(id, forKey: DefaultsKey.telegramLastUpdateID)
    }

    // MARK: - Cloud worker

    func loadCloudWorkerURL() -> String? {
        defaults.string(forKey: DefaultsKey.cloudWorkerURL)
    }

    func saveCloudWorkerURL(_ value: String?) {
        if let value, !value.isEmpty {
            defaults.set(value, forKey: DefaultsKey.cloudWorkerURL)
        } else {
            defaults.removeObject(forKey: DefaultsKey.cloudWorkerURL)
        }
    }

    // MARK: - Activity history

    func loadActivityRecords() -> [ActivityRecord] {
        guard let data = defaults.data(forKey: DefaultsKey.activityRecords),
              let records = try? JSONDecoder().decode([ActivityRecord].self, from: data) else {
            return []
        }
        return records
    }

    func saveActivityRecords(_ records: [ActivityRecord]) {
        guard let data = try? JSONEncoder().encode(records) else { return }
        defaults.set(data, forKey: DefaultsKey.activityRecords)
    }

    func loadLocalActivityDays() -> [String: ActivityDayStats] {
        loadActivityDays(forKey: DefaultsKey.localActivityDays)
    }

    func saveLocalActivityDays(_ days: [String: ActivityDayStats]) {
        saveActivityDays(days, forKey: DefaultsKey.localActivityDays)
    }

    func loadWorkerActivityDays() -> [String: ActivityDayStats] {
        loadActivityDays(forKey: DefaultsKey.workerActivityDays)
    }

    func saveWorkerActivityDays(_ days: [String: ActivityDayStats]) {
        saveActivityDays(days, forKey: DefaultsKey.workerActivityDays)
    }

    private func loadActivityDays(forKey key: String) -> [String: ActivityDayStats] {
        guard let data = defaults.data(forKey: key),
              let days = try? JSONDecoder().decode([String: ActivityDayStats].self, from: data) else {
            return [:]
        }
        return days
    }

    private func saveActivityDays(_ days: [String: ActivityDayStats], forKey key: String) {
        guard let data = try? JSONEncoder().encode(days) else { return }
        defaults.set(data, forKey: key)
    }

    // MARK: - Schedule and snooze

    func loadSchedule() -> ScheduleSettings {
        guard let data = defaults.data(forKey: DefaultsKey.schedule),
              let schedule = try? JSONDecoder().decode(ScheduleSettings.self, from: data) else {
            return .default
        }
        return schedule
    }

    func saveSchedule(_ schedule: ScheduleSettings) {
        guard let data = try? JSONEncoder().encode(schedule) else { return }
        defaults.set(data, forKey: DefaultsKey.schedule)
    }

    func loadLocalSnoozeUntil() -> Date? {
        defaults.object(forKey: DefaultsKey.localSnoozeUntil) as? Date
    }

    func saveLocalSnoozeUntil(_ date: Date?) {
        if let date {
            defaults.set(date, forKey: DefaultsKey.localSnoozeUntil)
        } else {
            defaults.removeObject(forKey: DefaultsKey.localSnoozeUntil)
        }
    }

    func loadLastDigestDayKey() -> String? {
        defaults.string(forKey: DefaultsKey.lastDigestDayKey)
    }

    func saveLastDigestDayKey(_ key: String?) {
        if let key, !key.isEmpty {
            defaults.set(key, forKey: DefaultsKey.lastDigestDayKey)
        } else {
            defaults.removeObject(forKey: DefaultsKey.lastDigestDayKey)
        }
    }

    // MARK: - Weekly earnings goal

    func loadWeeklyEarningsGoal() -> Double? {
        guard defaults.object(forKey: DefaultsKey.weeklyEarningsGoal) != nil else { return nil }
        let value = defaults.double(forKey: DefaultsKey.weeklyEarningsGoal)
        return value > 0 ? value : nil
    }

    func saveWeeklyEarningsGoal(_ goal: Double?) {
        if let goal, goal > 0 {
            defaults.set(goal, forKey: DefaultsKey.weeklyEarningsGoal)
        } else {
            defaults.removeObject(forKey: DefaultsKey.weeklyEarningsGoal)
        }
    }

    // MARK: - Logbook

    func loadBlockLogEntries() -> [String: BlockLogEntry] {
        guard let data = defaults.data(forKey: DefaultsKey.logbookEntries),
              let entries = try? JSONDecoder().decode([String: BlockLogEntry].self, from: data) else {
            return [:]
        }
        return entries
    }

    func saveBlockLogEntries(_ entries: [String: BlockLogEntry]) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: DefaultsKey.logbookEntries)
    }

    // MARK: - Weekly summary

    func loadLastWeeklySummaryWeekKey() -> String? {
        defaults.string(forKey: DefaultsKey.lastWeeklySummaryWeekKey)
    }

    func saveLastWeeklySummaryWeekKey(_ key: String?) {
        if let key, !key.isEmpty {
            defaults.set(key, forKey: DefaultsKey.lastWeeklySummaryWeekKey)
        } else {
            defaults.removeObject(forKey: DefaultsKey.lastWeeklySummaryWeekKey)
        }
    }
}

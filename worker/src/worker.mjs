// The always-on scanning engine that lives in the cloud worker.

import {
  FlexError,
  acceptOffer,
  dayKey,
  fetchOffers,
  matchOffer,
  refreshSession
} from "./flex.mjs";
import {
  answerTelegramCallback,
  dailyDigestText,
  getTelegramUpdates,
  parseTelegramCommand,
  sendTelegramAlert,
  sendTelegramMessage,
  telegramFiltersText,
  telegramStatusText,
  warehouseSummary,
  weeklySummaryText
} from "./telegram.mjs";
import {
  formatLocalTime,
  localDayKey,
  localMinuteOfDay,
  nextAllowedStart,
  normalizeSchedule,
  scheduleEvaluation
} from "./schedule.mjs";

const HEARTBEAT_INTERVAL_MS = 1000;

export class FlexbotWorker {
  constructor(store) {
    this.store = store;
    this.runtime = {
      state: "idle",
      message: null,
      heartbeatAt: null,
      isScanning: false,
      isAccepting: false,
      nextScanAt: null
    };
    this.fatalState = null;
    this.seenOfferIds = new Set();
    this.matchedNotified = new Set();
    this.missedNotified = new Set();
    this.acceptedOfferIds = new Set(store.data.acceptedOfferIds || []);
    this.heartbeatTimer = null;
    this.stopped = false;
    this.loopPromise = null;
    this.telegramLoopPromise = null;
    this.wakeResolvers = new Set();
  }

  start() {
    this.runtime.heartbeatAt = new Date().toISOString();
    this.heartbeatTimer = setInterval(() => {
      this.runtime.heartbeatAt = new Date().toISOString();
    }, HEARTBEAT_INTERVAL_MS);
    this.heartbeatTimer.unref?.();
    this.loopPromise = this.runLoop();
    this.telegramLoopPromise = this.runTelegramLoop();
  }

  async stop() {
    this.stopped = true;
    if (this.heartbeatTimer) clearInterval(this.heartbeatTimer);
    this.heartbeatTimer = null;
    this.wake();
    await Promise.allSettled([this.loopPromise, this.telegramLoopPromise]);
  }

  pair(token, payload) {
    this.store.setPairingToken(token);
    this.store.data.weeklyGoal = null;
    this.store.data.lastWeeklySummaryWeekKey = null;
    this.applyConfig(payload, { persist: false });
    this.store.data.paused = false;
    this.store.data.autoPaused = false;
    this.fatalState = null;
    this.seenOfferIds.clear();
    this.matchedNotified.clear();
    this.missedNotified.clear();
    this.acceptedOfferIds = new Set();
    this.store.data.acceptedOfferIds = [];
    this.store.data.lastAccepted = null;
    this.store.data.dailyStats = {};
    this.store.data.history = [];
    this.store.data.historyRevision = 0;
    this.store.data.lastScanAt = null;
    this.store.data.telegramUpdateOffset = Number(payload.telegramOffset) || 0;
    this.store.data.snoozeUntil = null;
    this.store.data.lastDigestDayKey = null;
    this.runtime.state = this.store.data.session ? "hunting" : "idle";
    this.runtime.message = null;
    this.runtime.isAccepting = false;
    this.runtime.isScanning = false;
    this.runtime.nextScanAt = null;
    this.store.save();
    return this.status();
  }

  applyConfig(payload = {}, { persist = true } = {}) {
    const data = this.store.data;
    const previous = JSON.stringify({
      filters: data.filters,
      warehouses: data.warehouses,
      session: data.session,
      telegram: data.telegram,
      timezoneOffsetMinutes: data.timezoneOffsetMinutes,
      intervalSeconds: data.intervalSeconds,
      schedule: data.schedule,
      weeklyGoal: data.weeklyGoal,
      weekStartWeekday: data.weekStartWeekday,
      lastWeeklySummaryWeekKey: data.lastWeeklySummaryWeekKey
    });

    if ("session" in payload) {
      data.session = typeof payload.session === "object" && payload.session !== null
        ? payload.session
        : null;
      if (data.session && typeof data.session.accessToken === "string") {
        this.fatalState = null;
        if (!data.paused && this.runtime.state !== "secured") {
          this.runtime.state = "hunting";
          this.runtime.message = null;
        }
      }
    }

    if ("filters" in payload && typeof payload.filters === "object" && payload.filters !== null) {
      data.filters = {
        minPay: finiteOr(payload.filters.minPay, 0),
        minDurationMinutes: Math.round(finiteOr(payload.filters.minDurationMinutes, 0)),
        startMinutes: Math.round(finiteOr(payload.filters.startMinutes, 0)),
        endMinutes: Math.round(finiteOr(payload.filters.endMinutes, 1439)),
        warehouseIDs: Array.isArray(payload.filters.warehouseIDs)
          ? payload.filters.warehouseIDs.filter((id) => typeof id === "string")
          : []
      };
    }

    if ("warehouses" in payload && Array.isArray(payload.warehouses)) {
      data.warehouses = payload.warehouses
        .filter((warehouse) => warehouse && typeof warehouse.id === "string")
        .map((warehouse) => ({
          id: warehouse.id,
          name: typeof warehouse.name === "string" && warehouse.name
            ? warehouse.name
            : `Warehouse ${warehouse.id.slice(0, 6)}`
        }));
    }

    if ("telegram" in payload) {
      const telegram = payload.telegram;
      const previous = data.telegram;
      const next = telegram && typeof telegram.botToken === "string" && telegram.botToken.trim()
        ? {
            botToken: telegram.botToken.trim(),
            chatID: typeof telegram.chatID === "string" ? telegram.chatID.trim() : String(telegram.chatID || "")
          }
        : null;
      if (previous?.botToken !== next?.botToken || previous?.chatID !== next?.chatID) {
        data.telegramUpdateOffset = 0;
      }
      data.telegram = next;
    }

    if ("timezoneOffsetMinutes" in payload) {
      data.timezoneOffsetMinutes = Math.round(finiteOr(payload.timezoneOffsetMinutes, 0));
    }

    if ("intervalSeconds" in payload) {
      data.intervalSeconds = Math.min(60, Math.max(1, Math.round(finiteOr(payload.intervalSeconds, 2))));
    }

    if ("schedule" in payload && payload.schedule && typeof payload.schedule === "object") {
      data.schedule = normalizeSchedule(payload.schedule);
    }

    if ("weeklyGoal" in payload) {
      const goal = Number(payload.weeklyGoal);
      data.weeklyGoal = Number.isFinite(goal) && goal > 0 ? goal : null;
    }

    if ("weekStartWeekday" in payload) {
      const weekday = Math.round(Number(payload.weekStartWeekday));
      if (weekday >= 1 && weekday <= 7) {
        data.weekStartWeekday = weekday;
      }
    }

    if ("lastWeeklySummaryWeekKey" in payload) {
      const incoming = payload.lastWeeklySummaryWeekKey;
      if (typeof incoming === "string" && incoming) {
        if (!data.lastWeeklySummaryWeekKey || incoming > data.lastWeeklySummaryWeekKey) {
          data.lastWeeklySummaryWeekKey = incoming;
        }
      }
    }

    const current = JSON.stringify({
      filters: data.filters,
      warehouses: data.warehouses,
      session: data.session,
      telegram: data.telegram,
      timezoneOffsetMinutes: data.timezoneOffsetMinutes,
      intervalSeconds: data.intervalSeconds,
      schedule: data.schedule,
      weeklyGoal: data.weeklyGoal,
      weekStartWeekday: data.weekStartWeekday,
      lastWeeklySummaryWeekKey: data.lastWeeklySummaryWeekKey
    });

    if (persist && current !== previous) {
      this.store.save();
    }
    if ("session" in payload || "filters" in payload || "warehouses" in payload || "schedule" in payload) {
      this.wake();
    }
  }

  pause() {
    const data = this.store.data;
    data.paused = true;
    data.autoPaused = false;
    this.runtime.state = "paused";
    this.runtime.message = null;
    this.runtime.isScanning = false;
    this.runtime.nextScanAt = null;
    this.wake();
    this.store.save();
    return this.status();
  }

  resume() {
    const data = this.store.data;
    data.paused = false;
    data.autoPaused = false;
    data.snoozeUntil = null;
    this.fatalState = null;
    if (!data.session) {
      this.runtime.state = "error";
      this.runtime.message = "No Amazon Flex session is connected.";
    } else {
      this.runtime.state = "hunting";
      this.runtime.message = null;
    }
    this.wake();
    this.store.save();
    return this.status();
  }

  snooze(minutes) {
    const data = this.store.data;
    const safeMinutes = Math.min(240, Math.max(1, Math.round(finiteOr(minutes, 15))));
    const until = new Date(Date.now() + safeMinutes * 60000);
    data.snoozeUntil = until.toISOString();
    const time = formatLocalTime(until, data.timezoneOffsetMinutes || 0);
    this.runtime.state = "snoozed";
    this.runtime.message = `Snoozed until ${time}.`;
    this.runtime.isScanning = false;
    this.runtime.nextScanAt = null;
    this.wake();
    this.store.save();
    return this.status();
  }

  unpair() {
    this.fatalState = null;
    this.seenOfferIds.clear();
    this.matchedNotified.clear();
    this.missedNotified.clear();
    this.acceptedOfferIds.clear();
    this.store.clearPairing();
    this.runtime.state = "idle";
    this.runtime.message = null;
    this.runtime.isScanning = false;
    this.runtime.isAccepting = false;
    this.runtime.nextScanAt = null;
    this.wake();
    return this.status();
  }

  status() {
    const data = this.store.data;
    const paired = this.store.isPaired();
    const today = this.dayStatsFor(new Date());
    const snoozeUntil = data.snoozeUntil ? new Date(data.snoozeUntil) : null;
    const snoozeActive = Boolean(snoozeUntil && snoozeUntil > new Date());
    let state;
    if (!paired) {
      state = "idle";
    } else if (data.paused) {
      state = data.autoPaused ? "secured" : "paused";
    } else if (this.fatalState) {
      state = this.fatalState;
    } else if (snoozeActive) {
      state = "snoozed";
    } else {
      state = this.runtime.state;
    }
    const scanning = paired && state === "hunting" && !data.paused;
    return {
      paired,
      state,
      message: this.fatalMessage() || this.runtime.message,
      isPaused: Boolean(data.paused),
      isScanning: scanning,
      isAccepting: Boolean(this.runtime.isAccepting),
      heartbeatAt: this.runtime.heartbeatAt || new Date().toISOString(),
      lastScanAt: data.lastScanAt,
      nextScanAt: scanning ? this.runtime.nextScanAt : null,
      scansToday: today.scans,
      offersSeenToday: today.offersSeen,
      matchesToday: today.matches,
      securedToday: today.secured,
      lastAccepted: data.lastAccepted,
      dailyStats: data.dailyStats || {},
      activityRevision: data.historyRevision || 0,
      snoozeUntil: snoozeActive ? data.snoozeUntil : null,
      lastWeeklySummaryWeekKey: data.lastWeeklySummaryWeekKey || null,
      intervalSeconds: data.intervalSeconds,
      hasSession: Boolean(data.session)
    };
  }

  fatalMessage() {
    if (this.fatalState === "session_expired") {
      return "Amazon session expired. Reconnect Amazon Flex in Flexbot Settings.";
    }
    if (this.fatalState === "verification_required") {
      return "Amazon asked for verification. Reconnect Amazon Flex in Flexbot Settings.";
    }
    return null;
  }

  ensureDayStats(now) {
    const data = this.store.data;
    if (!data.dailyStats || typeof data.dailyStats !== "object") data.dailyStats = {};
    const offset = data.timezoneOffsetMinutes || 0;
    const key = dayKey(now, offset);
    if (!data.dailyStats[key]) {
      data.dailyStats[key] = emptyDayStats();
    }
    this.pruneDayStats(now);
    return data.dailyStats[key];
  }

  dayStatsFor(now) {
    const data = this.store.data;
    const offset = data.timezoneOffsetMinutes || 0;
    const key = dayKey(now, offset);
    return data.dailyStats?.[key] || emptyDayStats();
  }

  pruneDayStats(now) {
    const data = this.store.data;
    const offset = data.timezoneOffsetMinutes || 0;
    const cutoff = dayKey(new Date(now.getTime() - 31 * 86400000), offset);
    for (const key of Object.keys(data.dailyStats || {})) {
      if (key < cutoff) delete data.dailyStats[key];
    }
  }

  recordActivity(offer, outcome, reason, timestamp = new Date()) {
    const data = this.store.data;
    if (!Array.isArray(data.history)) data.history = [];
    const id = `worker-${offer.offerId}`;
    const existingIndex = data.history.findIndex((record) => record.id === id);
    if (existingIndex >= 0) {
      const existing = data.history[existingIndex];
      if (existing.outcome === outcome && existing.reason === reason) {
        return false;
      }
      data.history.splice(existingIndex, 1);
    }
    data.history.unshift({
      id,
      offer,
      outcome,
      reason,
      timestamp: timestamp.toISOString()
    });
    if (data.history.length > 500) {
      data.history.length = 500;
    }
    data.historyRevision = (data.historyRevision || 0) + 1;
    return true;
  }

  getHistory() {
    return Array.isArray(this.store.data.history) ? this.store.data.history : [];
  }

  clearActivity() {
    const data = this.store.data;
    data.history = [];
    data.historyRevision = (data.historyRevision || 0) + 1;
    data.dailyStats = {};
    data.lastAccepted = null;
    if (data.autoPaused) data.autoPaused = false;
    this.seenOfferIds.clear();
    this.matchedNotified.clear();
    this.missedNotified.clear();
    this.store.save();
    return this.status();
  }

  async runLoop() {
    let networkFailures = 0;

    while (!this.stopped) {
      await this.sleep(250);
      const data = this.store.data;

      if (!this.store.isPaired()) {
        this.runtime.state = "idle";
        this.runtime.isScanning = false;
        continue;
      }
      await this.maybeSendDigest();
      await this.maybeSendWeeklySummary();
      if (data.paused) {
        this.runtime.isScanning = false;
        this.runtime.nextScanAt = null;
        if (this.runtime.state !== "secured") {
          this.runtime.state = "paused";
        }
        continue;
      }
      if (this.fatalState) {
        this.runtime.state = this.fatalState;
        this.runtime.isScanning = false;
        this.runtime.nextScanAt = null;
        continue;
      }
      if (!data.session || !data.filters || !Array.isArray(data.warehouses) || data.warehouses.length === 0) {
        this.runtime.state = "error";
        this.runtime.message = "Waiting for Flexbot to send the connected account and filters.";
        this.runtime.isScanning = false;
        await this.sleep(1000);
        continue;
      }

      const gateNow = new Date();
      const offset = data.timezoneOffsetMinutes || 0;
      if (data.snoozeUntil) {
        const snoozeUntil = new Date(data.snoozeUntil);
        if (snoozeUntil > gateNow) {
          this.runtime.state = "snoozed";
          this.runtime.message = `Snoozed until ${formatLocalTime(snoozeUntil, offset)}.`;
          this.runtime.isScanning = false;
          this.runtime.nextScanAt = null;
          const waitMs = Math.min(Math.max(snoozeUntil.getTime() - Date.now(), 1000), 30000);
          await this.sleep(waitMs);
          continue;
        }
        data.snoozeUntil = null;
        this.store.save();
      }

      const evaluation = scheduleEvaluation(data.schedule, gateNow, offset);
      if (!evaluation.allowed) {
        const next = nextAllowedStart(data.schedule, gateNow, offset);
        this.runtime.state = "scheduled_pause";
        this.runtime.isScanning = false;
        this.runtime.nextScanAt = null;
        this.runtime.message = next
          ? `${evaluation.reason} Resuming at ${formatLocalTime(next, offset)}.`
          : evaluation.reason;
        const waitMs = next
          ? Math.min(Math.max(next.getTime() - Date.now(), 1000), 30000)
          : 30000;
        await this.sleep(waitMs);
        continue;
      }

      this.runtime.state = "hunting";
      this.runtime.message = null;
      this.runtime.isScanning = true;
      const scanStartedAt = Date.now();
      this.runtime.nextScanAt = null;

      let offers;
      try {
        offers = await this.withSession((session) =>
          fetchOffers(session, data.filters, data.warehouses)
        );
      } catch (error) {
        this.runtime.isScanning = false;
        const outcome = this.handleScanFailure(error, networkFailures);
        networkFailures = outcome.networkFailures;
        if (outcome.delayMs > 0) await this.sleep(outcome.delayMs);
        continue;
      }

      networkFailures = 0;
      if (this.stopped) break;
      if (data.paused) continue;

      const now = new Date();
      const dayStats = this.ensureDayStats(now);
      data.lastScanAt = now.toISOString();
      dayStats.scans += 1;

      let haltedForAccept = false;
      let breakLoopDelay = null;

      for (const offer of offers) {
        if (this.stopped) break;
        if (data.paused) break;

        if (!this.seenOfferIds.has(offer.offerId)) {
          this.seenOfferIds.add(offer.offerId);
          dayStats.offersSeen += 1;
        }

        const result = matchOffer(offer, data.filters, data.timezoneOffsetMinutes || 0);
        if (!result.matched) {
          this.recordActivity(offer, "skipped", result.reason, now);
          continue;
        }
        if (this.acceptedOfferIds.has(offer.offerId)) continue;

        if (!this.matchedNotified.has(offer.offerId)) {
          this.matchedNotified.add(offer.offerId);
          dayStats.matches += 1;
          this.sendAlertSafely("matched", offer);
        }
        this.recordActivity(offer, "matched", "Meets every filter", now);

        this.runtime.isAccepting = true;
        try {
          await this.withSession((session) => acceptOffer(session, offer.offerId));
          this.runtime.isAccepting = false;

          const acceptedAt = new Date();
          data.lastAccepted = { offer, acceptedAt: acceptedAt.toISOString() };
          const acceptStats = this.ensureDayStats(acceptedAt);
          acceptStats.secured += 1;
          acceptStats.earnings += Number(offer.pay) || 0;
          this.recordActivity(offer, "accepted", "Accepted automatically", acceptedAt);
          this.acceptedOfferIds.add(offer.offerId);
          data.acceptedOfferIds = [...this.acceptedOfferIds].slice(-200);
          data.paused = true;
          data.autoPaused = true;
          this.runtime.state = "secured";
          this.runtime.message = "Block secured.";
          this.runtime.isScanning = false;
          this.runtime.nextScanAt = null;
          this.store.save();
          this.sendAlertSafely("accepted", offer);
          haltedForAccept = true;
          break;
        } catch (error) {
          this.runtime.isAccepting = false;
          const reason = acceptFailureReason(error);
          this.recordActivity(offer, "failed", reason);
          const shouldHalt = this.handleAcceptFailure(error, offer, reason);
          if (shouldHalt) {
            haltedForAccept = true;
            break;
          }
        }
      }

      this.store.save();

      const elapsed = Date.now() - scanStartedAt;
      const intervalMs = Math.max(500, (data.intervalSeconds || 2) * 1000);
      const remaining = Math.max(200, intervalMs - elapsed);
      if (!haltedForAccept && !this.fatalState && !data.paused && breakLoopDelay === null) {
        this.runtime.nextScanAt = new Date(Date.now() + remaining).toISOString();
        this.store.save();
        await this.sleep(remaining);
      } else if (breakLoopDelay !== null) {
        await this.sleep(breakLoopDelay);
      }
    }
  }

  handleScanFailure(error, networkFailures) {
    this.runtime.isScanning = false;
    if (error instanceof FlexError) {
      if (error.kind === "session_expired" || error.kind === "unauthorized") {
        this.fatalState = "session_expired";
        this.runtime.state = "session_expired";
        this.runtime.message = this.fatalMessage();
        return { networkFailures: 0, delayMs: 250 };
      }
      if (error.kind === "verification_required") {
        this.fatalState = "verification_required";
        this.runtime.state = "verification_required";
        this.runtime.message = this.fatalMessage();
        return { networkFailures: 0, delayMs: 250 };
      }
      if (error.kind === "rate_limited") {
        this.runtime.state = "hunting";
        this.runtime.message = "Amazon is rate limiting scans. Cooling down for 15 seconds.";
        return { networkFailures: 0, delayMs: 15000 };
      }
      if (error.kind === "network") {
        const failures = networkFailures + 1;
        this.runtime.state = "reconnecting";
        this.runtime.message = `${error.message} Reconnecting…`;
        return { networkFailures: failures, delayMs: Math.min(60000, 2000 * 2 ** Math.min(failures - 1, 5)) };
      }
      this.runtime.state = "error";
      this.runtime.message = error.message;
      return { networkFailures: networkFailures + 1, delayMs: 5000 };
    }
    this.runtime.state = "error";
    this.runtime.message = "Worker scan failed. Retrying…";
    return { networkFailures: networkFailures + 1, delayMs: 5000 };
  }

  handleAcceptFailure(error, offer, reason) {
    const data = this.store.data;
    if (error instanceof FlexError) {
      if (error.kind === "session_expired" || error.kind === "unauthorized") {
        this.fatalState = "session_expired";
        this.runtime.state = "session_expired";
        this.runtime.message = this.fatalMessage();
        this.sendAlertOnce("missed", offer, reason);
        return true;
      }
      if (error.kind === "verification_required") {
        this.fatalState = "verification_required";
        this.runtime.state = "verification_required";
        this.runtime.message = this.fatalMessage();
        this.sendAlertOnce("missed", offer, reason);
        return true;
      }
      if (error.kind === "rate_limited") {
        this.runtime.message = "Amazon is rate limiting accepts. Cooling down for 15 seconds.";
        return false;
      }
    }
    this.sendAlertOnce("missed", offer, reason);
    data.lastScanAt = new Date().toISOString();
    return false;
  }

  sendAlertOnce(kind, offer, reason) {
    if (this.missedNotified.has(offer.offerId)) return;
    this.missedNotified.add(offer.offerId);
    this.sendAlertSafely(kind, offer, reason);
  }

  async maybeSendDigest() {
    const data = this.store.data;
    const schedule = data.schedule;
    const telegram = data.telegram;
    if (!this.store.isPaired() || !schedule?.dailyDigestEnabled) return;
    if (!telegram?.botToken || !telegram?.chatID) return;
    const now = new Date();
    const offset = data.timezoneOffsetMinutes || 0;
    const minute = localMinuteOfDay(now, offset);
    const digestMinutes = Number(schedule.dailyDigestMinutes ?? 21 * 60);
    if (minute < digestMinutes) return;
    const key = localDayKey(now, offset);
    if (data.lastDigestDayKey === key) return;
    data.lastDigestDayKey = key;
    this.store.save();
    const stats = this.dayStatsFor(now);
    const text = dailyDigestText(stats, now, offset);
    try {
      await sendTelegramMessage(telegram, text, false);
    } catch (error) {
      console.error(`Telegram digest failed: ${error.message}`);
    }
  }

  async maybeSendWeeklySummary() {
    const data = this.store.data;
    const schedule = data.schedule;
    const weekly = schedule?.weeklySummary;
    const telegram = data.telegram;
    if (!this.store.isPaired() || !weekly) return;
    if (!telegram?.botToken || !telegram?.chatID) return;

    const offset = data.timezoneOffsetMinutes || 0;
    const now = new Date();
    const nowLocalMs = now.getTime() + offset * 60000;
    const shifted = new Date(nowLocalMs);
    const localDayStartMs = Date.UTC(
      shifted.getUTCFullYear(),
      shifted.getUTCMonth(),
      shifted.getUTCDate()
    );
    const weekStartWeekday = Number(data.weekStartWeekday) >= 1 && Number(data.weekStartWeekday) <= 7
      ? Number(data.weekStartWeekday)
      : 1;
    const currentSwiftWeekday = shifted.getUTCDay() + 1;
    const daysSinceWeekStart = (currentSwiftWeekday - weekStartWeekday + 7) % 7;
    const weekStartLocalMs = localDayStartMs - daysSinceWeekStart * 86400000;
    const weekKey = new Date(weekStartLocalMs).toISOString().slice(0, 10);
    if (data.lastWeeklySummaryWeekKey && data.lastWeeklySummaryWeekKey >= weekKey) return;

    const configuredWeekday = Number(weekly.weekday) >= 1 && Number(weekly.weekday) <= 7
      ? Number(weekly.weekday)
      : 2;
    const configuredMinutes = Number.isFinite(Number(weekly.minutes))
      ? Math.max(0, Math.min(1439, Math.round(Number(weekly.minutes))))
      : 9 * 60;
    const dayOffset = (configuredWeekday - weekStartWeekday + 7) % 7;
    const scheduledLocalMs = weekStartLocalMs + dayOffset * 86400000 + configuredMinutes * 60000;
    if (nowLocalMs < scheduledLocalMs) return;

    data.lastWeeklySummaryWeekKey = weekKey;
    this.store.save();

    const previousWeekStartMs = weekStartLocalMs - 7 * 86400000;
    const thisWeek = this.weeklyStatsForWeek(weekStartLocalMs);
    const previousWeek = this.weeklyStatsForWeek(previousWeekStartMs);
    const topWarehouse = this.topWarehouseForWeek(weekStartLocalMs, offset);
    const goal = Number(data.weeklyGoal) > 0 ? Number(data.weeklyGoal) : null;
    const text = weeklySummaryText({
      weekStartLocalMs,
      thisWeek,
      previousWeek,
      goal,
      topWarehouse
    });
    try {
      await sendTelegramMessage(telegram, text, false);
    } catch (error) {
      console.error(`Telegram weekly summary failed: ${error.message}`);
    }
  }

  weeklyStatsForWeek(weekStartLocalMs) {
    const data = this.store.data;
    let scans = 0;
    let blocksAccepted = 0;
    let estimatedEarnings = 0;
    for (let index = 0; index < 7; index += 1) {
      const key = new Date(weekStartLocalMs + index * 86400000).toISOString().slice(0, 10);
      const stats = data.dailyStats?.[key];
      if (!stats) continue;
      scans += Number(stats.scans) || 0;
      blocksAccepted += Number(stats.secured) || 0;
      estimatedEarnings += Number(stats.earnings) || 0;
    }
    return { scans, blocksAccepted, estimatedEarnings };
  }

  topWarehouseForWeek(weekStartLocalMs, offset) {
    const history = Array.isArray(this.store.data.history) ? this.store.data.history : [];
    const weekStartAbsMs = weekStartLocalMs - offset * 60000;
    const weekEndAbsMs = weekStartAbsMs + 7 * 86400000;
    const totals = new Map();
    for (const record of history) {
      if (record.outcome !== "accepted" || !record.offer) continue;
      const timestamp = Date.parse(record.timestamp);
      if (!Number.isFinite(timestamp) || timestamp < weekStartAbsMs || timestamp >= weekEndAbsMs) {
        continue;
      }
      const id = record.offer.warehouseId || record.offer.warehouseName || "unknown";
      const existing = totals.get(id) || {
        name: record.offer.warehouseName || "Warehouse",
        earnings: 0
      };
      existing.earnings += Number(record.offer.pay) || 0;
      totals.set(id, existing);
    }
    let best = null;
    for (const entry of totals.values()) {
      if (!best || entry.earnings > best.earnings) best = entry;
    }
    return best && best.earnings > 0 ? best : null;
  }

  async runTelegramLoop() {
    while (!this.stopped) {
      const data = this.store.data;
      const telegram = data.telegram;
      if (!this.store.isPaired() || !telegram?.botToken || !telegram?.chatID) {
        await this.sleep(1000);
        continue;
      }
      try {
        const updates = await getTelegramUpdates(telegram, data.telegramUpdateOffset || 0);
        if (this.stopped) break;
        for (const update of updates) {
          const updateId = Number(update.update_id || 0);
          if (updateId > (data.telegramUpdateOffset || 0)) {
            data.telegramUpdateOffset = updateId;
            this.store.save();
          }
          await this.handleTelegramUpdate(update, telegram);
        }
      } catch {
        if (this.stopped) break;
        await this.sleep(5000);
      }
    }
  }

  async handleTelegramUpdate(update, telegram) {
    const chatID = String(
      update?.message?.chat?.id ??
      update?.callback_query?.message?.chat?.id ??
      ""
    );
    if (!chatID || chatID !== String(telegram.chatID)) return;

    const callback = update.callback_query;
    if (callback) {
      const action = String(callback.data || "").toLowerCase();
      if (action === "pause") {
        const wasPaused = this.store.data.paused;
        if (!wasPaused) this.pause();
        await answerTelegramCallback(telegram, callback.id, wasPaused ? "Already paused" : "Paused");
        await sendTelegramMessage(
          telegram,
          wasPaused
            ? "Flexbot is already paused. Send /resume to continue."
            : "Paused. Flexbot is not hunting. Send /resume to continue."
        );
      } else if (action === "resume") {
        const result = this.resume();
        await answerTelegramCallback(telegram, callback.id, result.isScanning ? "Hunting" : "Resumed");
        await sendTelegramMessage(
          telegram,
          result.isScanning
            ? "Hunting resumed. Flexbot is watching for blocks that match your filters."
            : "Flexbot couldn't start hunting. Check the schedule or Amazon Flex in Flexbot Settings."
        );
      } else if (action.startsWith("snooze:")) {
        const minutes = Number(action.slice("snooze:".length));
        if ([15, 30, 60].includes(minutes)) {
          const status = this.snooze(minutes);
          const untilTime = formatLocalTime(new Date(status.snoozeUntil), this.store.data.timezoneOffsetMinutes || 0);
          await answerTelegramCallback(telegram, callback.id, `Snoozed ${minutes}m`);
          await sendTelegramMessage(
            telegram,
            `Snoozed for ${minutes} minutes. Flexbot resumes at ${untilTime}.`
          );
        } else {
          await answerTelegramCallback(telegram, callback.id);
        }
      } else {
        await answerTelegramCallback(telegram, callback.id);
      }
      return;
    }

    const command = parseTelegramCommand(update?.message?.text);
    if (!command) return;

    let reply;
    switch (command) {
      case "start":
        reply = "Flexbot cloud worker is connected to this chat.\nCommands: /status · /pause · /resume · /filters · /stop";
        break;
      case "status":
        reply = telegramStatusText(this.telegramStateSnapshot());
        break;
      case "filters":
        reply = telegramFiltersText(
          this.store.data.filters || {},
          warehouseSummary(this.store.data.filters, this.store.data.warehouses)
        );
        break;
      case "pause":
        if (this.store.data.paused) {
          reply = "Flexbot is already paused. Send /resume to continue.";
        } else {
          this.pause();
          reply = "Paused. Flexbot is not hunting. Send /resume to continue.";
        }
        break;
      case "resume": {
        const result = this.resume();
        reply = result.isScanning
          ? "Hunting resumed. Flexbot is watching for blocks that match your filters."
          : "Flexbot couldn't start hunting. Check Amazon Flex in Flexbot Settings.";
        break;
      }
      case "stop":
        if (this.store.data.paused) {
          reply = "Flexbot is already stopped. Send /resume to start hunting.";
        } else {
          this.pause();
          reply = "Stopped. Flexbot is idle. Send /resume to hunt again.";
        }
        break;
      default:
        reply = "Available commands: /status · /pause · /resume · /filters · /stop";
        break;
    }
    await sendTelegramMessage(telegram, reply, command === "start" || command === "status");
  }

  telegramStateSnapshot() {
    const status = this.status();
    const data = this.store.data;
    const filters = data.filters || {
      minPay: 0,
      minDurationMinutes: 0,
      startMinutes: 0,
      endMinutes: 1439,
      warehouseIDs: []
    };
    const summary = warehouseSummary(filters, data.warehouses);
    let stateTitle;
    if (!status.paired) stateTitle = "Idle";
    else if (data.paused && data.autoPaused) stateTitle = "Block secured";
    else if (data.paused) stateTitle = "Paused";
    else if (status.state === "snoozed") stateTitle = "Snoozed";
    else if (status.state === "scheduled_pause") stateTitle = "Outside scan window";
    else if (status.state === "session_expired") stateTitle = "Amazon session expired";
    else if (status.state === "verification_required") stateTitle = "Verification required";
    else if (status.state === "reconnecting") stateTitle = "Reconnecting";
    else if (status.state === "error") stateTitle = "Worker error";
    else if (status.isScanning) stateTitle = "Hunting blocks";
    else stateTitle = "Idle";
    return {
      stateTitle,
      modeTitle: "Cloud worker · Amazon Flex",
      scansToday: status.scansToday,
      offersSeenToday: status.offersSeenToday,
      matchesToday: status.matchesToday,
      securedToday: status.securedToday,
      lastScanAt: status.lastScanAt,
      filters,
      warehouseSummary: summary
    };
  }

  sendAlertSafely(kind, offer, reason) {
    const telegram = this.store.data.telegram;
    if (!telegram?.botToken || !telegram?.chatID) return;
    sendTelegramAlert(telegram, kind, offer, reason).catch((error) => {
      console.error(`Telegram alert failed: ${error.message}`);
    });
  }

  async withSession(operation) {
    const session = this.store.data.session;
    if (!session) {
      throw new FlexError("session_expired", "No Amazon Flex session is connected.");
    }
    try {
      return await operation(session);
    } catch (error) {
      if (error instanceof FlexError && error.kind === "unauthorized") {
        const refreshed = await refreshSession(session);
        this.store.data.session = refreshed;
        this.store.save();
        try {
          return await operation(refreshed);
        } catch (retryError) {
          if (retryError instanceof FlexError && retryError.kind === "unauthorized") {
            throw new FlexError("session_expired", "Amazon session expired.");
          }
          throw retryError;
        }
      }
      throw error;
    }
  }

  sleep(ms) {
    if (this.stopped || ms <= 0) return Promise.resolve();
    return new Promise((resolve) => {
      let settled = false;
      const finish = () => {
        if (settled) return;
        settled = true;
        clearTimeout(timer);
        this.wakeResolvers.delete(finish);
        resolve();
      };
      const timer = setTimeout(finish, ms);
      this.wakeResolvers.add(finish);
    });
  }

  wake() {
    const resolvers = [...this.wakeResolvers];
    this.wakeResolvers.clear();
    for (const resolver of resolvers) resolver();
  }
}

function acceptFailureReason(error) {
  if (error instanceof FlexError) {
    switch (error.kind) {
      case "offer_unavailable":
        return "That block was no longer available.";
      case "rate_limited":
        return "Amazon was rate limiting accepts.";
      case "verification_required":
        return "Amazon asked for verification.";
      case "session_expired":
      case "unauthorized":
        return "Amazon session expired.";
      default:
        return error.message;
    }
  }
  return "Flexbot couldn't accept that block.";
}

function finiteOr(value, fallback) {
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}

function emptyDayStats() {
  return { scans: 0, offersSeen: 0, matches: 0, secured: 0, earnings: 0 };
}

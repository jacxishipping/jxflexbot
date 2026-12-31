import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import os from "node:os";
import path from "node:path";

import { allowsStart, dayKey, mapOffers, matchOffer } from "../src/flex.mjs";
import { nextAllowedStart, normalizeDay, normalizeSchedule, scheduleEvaluation } from "../src/schedule.mjs";
import { StateStore } from "../src/store.mjs";
import { FlexbotWorker } from "../src/worker.mjs";
import { dailyDigestText, weeklySummaryText } from "../src/telegram.mjs";

function offer(overrides = {}) {
  return {
    offerId: "offer-1",
    warehouseId: "dlv2",
    warehouseName: "DLV2 · North Valley Station",
    locationDetail: null,
    pay: 92,
    currencyCode: "USD",
    startTime: "2026-06-15T09:00:00.000Z",
    endTime: "2026-06-15T13:00:00.000Z",
    isSurge: false,
    receivedAt: "2026-06-15T08:00:00.000Z",
    source: "live",
    ...overrides
  };
}

function filters(overrides = {}) {
  return {
    minPay: 70,
    minDurationMinutes: 180,
    startMinutes: 6 * 60,
    endMinutes: 22 * 60,
    warehouseIDs: ["dlv2"],
    ...overrides
  };
}

test("matches an offer inside the filters", () => {
  const result = matchOffer(offer(), filters(), 0);
  assert.equal(result.matched, true);
});

test("rejects low pay, short blocks, unselected warehouse and outside hours", () => {
  assert.equal(matchOffer(offer({ pay: 50 }), filters(), 0).matched, false);
  assert.equal(
    matchOffer(
      offer({ startTime: "2026-06-15T09:00:00.000Z", endTime: "2026-06-15T10:30:00.000Z" }),
      filters(),
      0
    ).matched,
    false
  );
  assert.equal(matchOffer(offer({ warehouseId: "other" }), filters(), 0).matched, false);
  assert.equal(matchOffer(offer(), filters({ startMinutes: 10 * 60, endMinutes: 12 * 60 }), 0).matched, false);
});

test("uses the driver's timezone offset for start windows", () => {
  const date = new Date("2026-06-15T22:00:00.000Z");
  assert.equal(allowsStart(date, { startMinutes: 8 * 60, endMinutes: 22 * 60 }, -300), true);
  assert.equal(allowsStart(date, { startMinutes: 8 * 60, endMinutes: 22 * 60 }, 300), false);
});

test("day keys advance at midnight in the driver's timezone", () => {
  const date = new Date("2026-06-16T03:00:00.000Z");
  assert.equal(dayKey(date, -300), "2026-06-15");
  assert.equal(dayKey(date, 300), "2026-06-16");
});

test("maps raw Flex offers", () => {
  const mapped = mapOffers(
    [{
      offerId: "abc",
      serviceAreaId: "dlv2",
      startTime: 1_781_000_000_000,
      endTime: 1_781_014_400_000,
      rateInfo: { priceAmount: 92, currency: "USD", isSurge: true },
      startingLocation: { startingLocationName: "Gate 4" }
    }],
    new Map([["dlv2", "DLV2 · North Valley Station"]])
  );
  assert.equal(mapped.length, 1);
  assert.equal(mapped[0].pay, 92);
  assert.equal(mapped[0].warehouseName, "DLV2 · North Valley Station");
  assert.equal(mapped[0].locationDetail, "Gate 4");
});

test("state store encrypts, persists and hashes the pairing token", () => {
  const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-"));
  try {
    const store = new StateStore(directory);
    assert.equal(store.isPaired(), false);
    store.setPairingToken("pairing-token-123456");
    store.data.session = {
      refreshToken: "refresh",
      accessToken: "access",
      cookieHeader: "session-id=abc",
      instanceId: "instance",
      connectedAt: new Date().toISOString()
    };
    store.data.filters = filters();
    store.data.warehouses = [{ id: "dlv2", name: "DLV2" }];
    store.save();
    assert.equal(store.data.pairing.hash.includes("123456"), false);
    assert.equal(store.verifyToken("pairing-token-123456"), true);
    assert.equal(store.verifyToken("wrong-token"), false);

    const reopened = new StateStore(directory);
    assert.equal(reopened.isPaired(), true);
    assert.equal(reopened.data.session.refreshToken, "refresh");
    assert.equal(reopened.data.filters.minPay, 70);
    assert.equal(reopened.verifyToken("pairing-token-123456"), true);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("worker pairs, pauses, resumes and unpairs", () => {
  const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-"));
  try {
    const store = new StateStore(directory);
    const worker = new FlexbotWorker(store);
    worker.runtime.heartbeatAt = new Date().toISOString();

    const paired = worker.pair("pairing-token-123456", {
      session: {
        refreshToken: "refresh",
        accessToken: "access",
        cookieHeader: "",
        instanceId: "instance",
        connectedAt: new Date().toISOString()
      },
      filters: filters(),
      warehouses: [{ id: "dlv2", name: "DLV2 · North Valley Station" }],
      timezoneOffsetMinutes: -420
    });
    assert.equal(paired.paired, true);
    assert.equal(paired.state, "hunting");
    assert.equal(paired.isScanning, true);
    assert.equal(paired.isPaused, false);

    const paused = worker.pause();
    assert.equal(paused.state, "paused");
    assert.equal(paused.isPaused, true);
    assert.equal(paused.isScanning, false);

    const resumed = worker.resume();
    assert.equal(resumed.state, "hunting");
    assert.equal(resumed.isPaused, false);

    const unpaired = worker.unpair();
    assert.equal(unpaired.paired, false);
    assert.equal(unpaired.state, "idle");
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("worker records, deduplicates, summarizes and clears activity history", () => {
  const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-"));
  try {
    const store = new StateStore(directory);
    const worker = new FlexbotWorker(store);
    worker.runtime.heartbeatAt = new Date().toISOString();
    worker.pair("pairing-token-123456", {
      session: {
        refreshToken: "refresh",
        accessToken: "access",
        cookieHeader: "",
        instanceId: "instance",
        connectedAt: "2026-06-15T08:00:00.000Z"
      },
      filters: filters(),
      warehouses: [{ id: "dlv2", name: "DLV2 · North Valley Station" }],
      timezoneOffsetMinutes: 0
    });

    const day = new Date();
    const dayKeyValue = day.toISOString().slice(0, 10);
    const stats = worker.ensureDayStats(day);
    stats.scans = 5;
    stats.offersSeen = 2;
    stats.matches = 1;
    stats.secured = 1;
    stats.earnings = 92;
    store.save();

    const statusWithStats = worker.status();
    assert.equal(statusWithStats.scansToday, 5);
    assert.equal(statusWithStats.matchesToday, 1);
    assert.equal(statusWithStats.securedToday, 1);
    assert.equal(statusWithStats.dailyStats[dayKeyValue].earnings, 92);
    assert.equal(statusWithStats.activityRevision, 0);

    const low = offer({ offerId: "offer-low", pay: 50 });
    assert.equal(worker.recordActivity(low, "skipped", "Below $70 minimum", day), true);
    assert.equal(worker.recordActivity(low, "skipped", "Below $70 minimum", day), false);
    assert.equal(worker.status().activityRevision, 1);
    assert.equal(worker.getHistory().length, 1);
    assert.equal(worker.getHistory()[0].id, "worker-offer-low");
    assert.equal(worker.getHistory()[0].outcome, "skipped");

    assert.equal(worker.recordActivity(low, "matched", "Meets every filter", day), true);
    assert.equal(worker.status().activityRevision, 2);
    assert.equal(worker.getHistory().length, 1);
    assert.equal(worker.getHistory()[0].outcome, "matched");

    const cleared = worker.clearActivity();
    assert.equal(cleared.activityRevision, 3);
    assert.equal(worker.getHistory().length, 0);
    assert.equal(Object.keys(cleared.dailyStats).length, 0);
    assert.equal(cleared.scansToday, 0);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("worker schedule evaluates weekday/weekend windows, quiet hours and next window", () => {
  const schedule = {
    isEnabled: true,
    weekday: {
      isEnabled: true,
      startMinutes: 6 * 60,
      endMinutes: 22 * 60,
      quietHoursEnabled: true,
      quietStartMinutes: 12 * 60,
      quietEndMinutes: 13 * 60
    },
    weekend: {
      isEnabled: false,
      startMinutes: 6 * 60,
      endMinutes: 22 * 60,
      quietHoursEnabled: false,
      quietStartMinutes: 22 * 60,
      quietEndMinutes: 6 * 60
    },
    dailyDigestEnabled: true,
    dailyDigestMinutes: 21 * 60
  };

  // Monday June 15, 2026 and Saturday June 20, 2026.
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T10:00:00.000Z")).allowed, true);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T12:30:00.000Z")).allowed, false);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T12:30:00.000Z")).reason, "Quiet hours are on.");
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-20T10:00:00.000Z")).allowed, false);

  const next = nextAllowedStart(schedule, new Date("2026-06-15T12:30:00.000Z"));
  assert.equal(next.toISOString(), "2026-06-15T13:00:00.000Z");
});

test("worker merges multiple windows, subtracts quiet hours and migrates legacy days", () => {
  const weekday = normalizeDay({
    isEnabled: true,
    windows: [
      { startMinutes: 6 * 60, endMinutes: 10 * 60 },
      { startMinutes: 9 * 60, endMinutes: 12 * 60 }
    ],
    quietHoursEnabled: true,
    quietStartMinutes: 10 * 60,
    quietEndMinutes: 11 * 60
  });
  const weekend = normalizeDay({
    isEnabled: true,
    startMinutes: 8 * 60,
    endMinutes: 12 * 60
  });
  assert.equal(weekend.windows.length, 1);
  assert.equal(weekend.windows[0].startMinutes, 8 * 60);
  assert.equal(weekend.windows[0].endMinutes, 12 * 60);

  const schedule = {
    isEnabled: true,
    weekday,
    weekend,
    dailyDigestEnabled: true,
    dailyDigestMinutes: 21 * 60
  };

  // Monday June 15, 2026.
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T08:00:00.000Z")).allowed, true);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T10:30:00.000Z")).allowed, false);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T10:30:00.000Z")).reason, "Quiet hours are on.");
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T11:30:00.000Z")).allowed, true);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T12:30:00.000Z")).allowed, false);
  assert.equal(scheduleEvaluation(schedule, new Date("2026-06-15T12:30:00.000Z")).reason, "Outside your scanning windows.");

  const next = nextAllowedStart(schedule, new Date("2026-06-15T10:30:00.000Z"));
  assert.equal(next.toISOString(), "2026-06-15T11:00:00.000Z");
});

test("worker snooze pauses scanning and resume clears it", () => {
  const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-"));
  try {
    const store = new StateStore(directory);
    const worker = new FlexbotWorker(store);
    worker.runtime.heartbeatAt = new Date().toISOString();
    worker.pair("pairing-token-123456", {
      session: {
        refreshToken: "refresh",
        accessToken: "access",
        cookieHeader: "",
        instanceId: "instance",
        connectedAt: new Date().toISOString()
      },
      filters: filters(),
      warehouses: [{ id: "dlv2", name: "DLV2" }],
      timezoneOffsetMinutes: 0
    });

    const snoozed = worker.snooze(30);
    assert.equal(snoozed.state, "snoozed");
    assert.equal(snoozed.isScanning, false);
    assert.ok(snoozed.snoozeUntil);
    const until = new Date(snoozed.snoozeUntil).getTime();
    assert.ok(until > Date.now() + 29 * 60000);

    const resumed = worker.resume();
    assert.equal(resumed.state, "hunting");
    assert.equal(resumed.snoozeUntil, null);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

test("daily digest includes scans, matches, accepted blocks and earnings", () => {
  const text = dailyDigestText(
    { scans: 42, offersSeen: 12, matches: 3, secured: 1, earnings: 92 },
    new Date("2026-06-17T12:00:00.000Z"),
    0
  );
  assert.match(text, /daily digest/i);
  assert.match(text, /Scans: 42/);
  assert.match(text, /Matches: 3/);
  assert.match(text, /Blocks accepted: 1/);
  assert.match(text, /\$92/);
});

test("weekly summary normalizes settings, builds comparison text and dedupes last week", () => {
  const normalized = normalizeSchedule({
    isEnabled: true,
    weekday: { isEnabled: true, windows: [{ startMinutes: 360, endMinutes: 1320 }] },
    weekend: { isEnabled: true, windows: [{ startMinutes: 360, endMinutes: 1320 }] },
    weeklySummary: { weekday: 3, minutes: 600 },
    dailyDigestEnabled: true,
    dailyDigestMinutes: 1260
  });
  assert.equal(normalized.weeklySummary.weekday, 3);
  assert.equal(normalized.weeklySummary.minutes, 600);
  assert.equal(normalizeSchedule({ isEnabled: true }).weeklySummary, null);

  const text = weeklySummaryText({
    weekStartLocalMs: Date.UTC(2026, 5, 14),
    thisWeek: { scans: 15, blocksAccepted: 2, estimatedEarnings: 150 },
    previousWeek: { scans: 20, blocksAccepted: 1, estimatedEarnings: 80 },
    goal: 400,
    topWarehouse: { name: "DLV2 · North Valley Station", earnings: 150 }
  });
  assert.match(text, /This week/);
  assert.match(text, /Previous week/);
  assert.match(text, /Blocks accepted: 2/);
  assert.match(text, /Estimated earnings: \$150/);
  assert.match(text, /earnings \+\$70/);
  assert.match(text, /Weekly goal: \$400/);
  assert.match(text, /38% reached/);
  assert.match(text, /\$250 to go/);
  assert.match(text, /Top warehouse: DLV2 · North Valley Station \(\$150\)/);

  const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-"));
  try {
    const store = new StateStore(directory);
    const worker = new FlexbotWorker(store);
    worker.runtime.heartbeatAt = new Date().toISOString();
    worker.pair("pairing-token-123456", {
      session: {
        refreshToken: "refresh",
        accessToken: "access",
        cookieHeader: "",
        instanceId: "instance",
        connectedAt: new Date().toISOString()
      },
      filters: filters(),
      warehouses: [{ id: "dlv2", name: "DLV2" }],
      weeklyGoal: 500,
      weekStartWeekday: 1,
      lastWeeklySummaryWeekKey: "2026-06-14",
      timezoneOffsetMinutes: 0
    });
    assert.equal(worker.store.data.weeklyGoal, 500);
    assert.equal(worker.store.data.weekStartWeekday, 1);
    assert.equal(worker.store.data.lastWeeklySummaryWeekKey, "2026-06-14");
    assert.equal(worker.status().lastWeeklySummaryWeekKey, "2026-06-14");

    worker.applyConfig({ lastWeeklySummaryWeekKey: "2026-06-07", weeklyGoal: null });
    assert.equal(worker.store.data.lastWeeklySummaryWeekKey, "2026-06-14");
    assert.equal(worker.store.data.weeklyGoal, null);
  } finally {
    rmSync(directory, { recursive: true, force: true });
  }
});

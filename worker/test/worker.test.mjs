import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync } from "node:fs";
import os from "node:os";
import path from "node:path";

import { allowsStart, dayKey, mapOffers, matchOffer } from "../src/flex.mjs";
import { StateStore } from "../src/store.mjs";
import { FlexbotWorker } from "../src/worker.mjs";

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

    test("worker exposes safe dashboard state and rotates Telegram without returning tokens", () => {
      const directory = mkdtempSync(path.join(os.tmpdir(), "flexbot-worker-dashboard-"));
      try {
        const store = new StateStore(directory);
        const worker = new FlexbotWorker(store);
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
          telegram: { botToken: "telegram-secret", chatID: "123" }
        });

        const status = worker.status();
        assert.equal(status.telegramConfigured, true);
        assert.equal(status.telegramChatID, "123");
        assert.equal(status.botToken, undefined);
        assert.deepEqual(status.filters, filters());

        worker.applyConfig({ telegram: { chatID: "456" } });
        assert.equal(store.data.telegram.botToken, "telegram-secret");
        assert.equal(store.data.telegram.chatID, "456");

        worker.applyConfig({ telegram: null });
        assert.equal(store.data.telegram, null);
        assert.equal(worker.status().telegramConfigured, false);
      } finally {
        rmSync(directory, { recursive: true, force: true });
      }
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

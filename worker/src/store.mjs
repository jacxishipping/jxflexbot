// Encrypted, crash-safe persistence for the Flexbot cloud worker.

import {
  createCipheriv,
  createDecipheriv,
  createHash,
  randomBytes,
  timingSafeEqual
} from "node:crypto";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  readFileSync,
  renameSync,
  writeFileSync
} from "node:fs";
import path from "node:path";
import { normalizeSchedule } from "./schedule.mjs";

const EMPTY_STATE = {
  version: 1,
  pairing: null,
  session: null,
  filters: null,
  warehouses: [],
  telegram: null,
  timezoneOffsetMinutes: 0,
  intervalSeconds: 2,
  paused: false,
  autoPaused: false,
  lastScanAt: null,
  dailyStats: {},
  history: [],
  historyRevision: 0,
  lastAccepted: null,
  acceptedOfferIds: [],
  schedule: null,
  weeklyGoal: null,
  weekStartWeekday: 1,
  lastWeeklySummaryWeekKey: null,
  snoozeUntil: null,
  lastDigestDayKey: null,
  telegramUpdateOffset: 0
};

export class StateStore {
  constructor(dataDir = process.env.WORKER_DATA_DIR || "./data") {
    this.dataDir = path.resolve(dataDir);
    mkdirSync(this.dataDir, { recursive: true, mode: 0o700 });
    this.keyPath = path.join(this.dataDir, "master.key");
    this.statePath = path.join(this.dataDir, "state.enc");
    this.key = this.loadOrCreateKey();
    this.data = this.load();
  }

  loadOrCreateKey() {
    if (existsSync(this.keyPath)) {
      const existing = readFileSync(this.keyPath, "utf8").trim();
      const key = Buffer.from(existing, "base64");
      if (key.length === 32) return key;
    }
    const key = randomBytes(32);
    writeFileSync(this.keyPath, key.toString("base64") + "\n", { mode: 0o600 });
    chmodSync(this.keyPath, 0o600);
    return key;
  }

  load() {
    if (!existsSync(this.statePath)) {
      return structuredClone(EMPTY_STATE);
    }
    try {
      const raw = readFileSync(this.statePath);
      const iv = raw.subarray(0, 12);
      const tag = raw.subarray(12, 28);
      const ciphertext = raw.subarray(28);
      const decipher = createDecipheriv("aes-256-gcm", this.key, iv);
      decipher.setAuthTag(tag);
      const plaintext = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
      const parsed = JSON.parse(plaintext.toString("utf8"));
      const merged = {
        ...structuredClone(EMPTY_STATE),
        ...parsed
      };
      merged.dailyStats = { ...(parsed.dailyStats || {}) };
      merged.history = Array.isArray(parsed.history) ? parsed.history : [];
      merged.historyRevision = Number(parsed.historyRevision) || 0;
      if (parsed.schedule) {
        merged.schedule = normalizeSchedule(parsed.schedule);
      }
      if (parsed.stats?.dayKey && !merged.dailyStats[parsed.stats.dayKey]) {
        merged.dailyStats[parsed.stats.dayKey] = {
          scans: Number(parsed.stats.scans) || 0,
          offersSeen: Number(parsed.stats.offersSeen) || 0,
          matches: Number(parsed.stats.matches) || 0,
          secured: Number(parsed.stats.secured) || 0,
          earnings: Number(parsed.stats.earnings) || 0
        };
      }
      delete merged.stats;
      return merged;
    } catch (error) {
      console.error("Flexbot worker could not read saved state; starting fresh.", error.message);
      return structuredClone(EMPTY_STATE);
    }
  }

  save() {
    const plaintext = Buffer.from(JSON.stringify(this.data), "utf8");
    const iv = randomBytes(12);
    const cipher = createCipheriv("aes-256-gcm", this.key, iv);
    const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
    const tag = cipher.getAuthTag();
    const payload = Buffer.concat([iv, tag, ciphertext]);
    const temporaryPath = `${this.statePath}.${process.pid}.tmp`;
    writeFileSync(temporaryPath, payload, { mode: 0o600 });
    renameSync(temporaryPath, this.statePath);
    chmodSync(this.statePath, 0o600);
  }

  isPaired() {
    return Boolean(this.data.pairing && this.data.session);
  }

  setPairingToken(token) {
    const salt = randomBytes(16);
    const hash = hashToken(token, salt);
    this.data.pairing = {
      salt: salt.toString("hex"),
      hash: hash.toString("hex"),
      pairedAt: new Date().toISOString()
    };
  }

  verifyToken(token) {
    const pairing = this.data.pairing;
    if (!pairing || !token) return false;
    try {
      const salt = Buffer.from(pairing.salt, "hex");
      const expected = Buffer.from(pairing.hash, "hex");
      const actual = hashToken(token, salt);
      return actual.length === expected.length && timingSafeEqual(actual, expected);
    } catch {
      return false;
    }
  }

  clearPairing() {
    this.data.pairing = null;
    this.data.session = null;
    this.data.filters = null;
    this.data.warehouses = [];
    this.data.paused = false;
    this.data.autoPaused = false;
    this.data.telegram = null;
    this.data.telegramUpdateOffset = 0;
    this.data.lastScanAt = null;
    this.data.dailyStats = {};
    this.data.history = [];
    this.data.historyRevision = 0;
    this.data.lastAccepted = null;
    this.data.acceptedOfferIds = [];
    this.data.schedule = null;
    this.data.weeklyGoal = null;
    this.data.weekStartWeekday = 1;
    this.data.lastWeeklySummaryWeekKey = null;
    this.data.snoozeUntil = null;
    this.data.lastDigestDayKey = null;
    this.save();
  }
}

function hashToken(token, salt) {
  return createHash("sha256").update(salt).update(String(token)).digest();
}

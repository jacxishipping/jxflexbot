// Outgoing Telegram alerts and bot commands from the cloud worker.

import { formatAlert } from "./flex.mjs";

export function parseTelegramCommand(text) {
  if (typeof text !== "string") return null;
  const trimmed = text.trim();
  if (!trimmed.startsWith("/")) return null;
  const first = trimmed.split(/\s+/)[0] || "";
  const name = first
    .slice(1)
    .split("@")[0]
    .toLowerCase();
  switch (name) {
    case "start": return "start";
    case "status": return "status";
    case "pause": return "pause";
    case "resume": return "resume";
    case "filters": return "filters";
    case "stop": return "stop";
    default: return "unknown";
  }
}

export async function getTelegramUpdates(telegram, offset) {
  const url = `https://api.telegram.org/bot${telegram.botToken}/getUpdates`;
  const body = {
    timeout: 20,
    allowed_updates: ["message", "callback_query"]
  };
  if (offset > 0) body.offset = offset + 1;
  const response = await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(45000)
  });
  const json = await response.json().catch(() => null);
  if (!response.ok || !json?.ok) {
    throw new Error(json?.description || `Telegram request failed (HTTP ${response.status}).`);
  }
  return Array.isArray(json.result) ? json.result : [];
}

export async function answerTelegramCallback(telegram, callbackId, text) {
  const url = `https://api.telegram.org/bot${telegram.botToken}/answerCallbackQuery`;
  const payload = { callback_query_id: callbackId };
  if (text) payload.text = text;
  await fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
    signal: AbortSignal.timeout(15000)
  }).catch(() => null);
}

export function telegramStatusText(state) {
  const lines = [
    "Flexbot status",
    `State: ${state.stateTitle}`,
    `Mode: ${state.modeTitle}`,
    `Scans today: ${state.scansToday}`,
    `Offers seen today: ${state.offersSeenToday}`,
    `Matches today: ${state.matchesToday}`,
    `Secured today: ${state.securedToday}`
  ];
  if (state.lastScanAt) {
    lines.push(`Last scan: ${new Date(state.lastScanAt).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" })}`);
  }
  lines.push(`Filters: ${filtersSummary(state.filters, state.warehouseSummary)}`);
  return lines.join("\n");
}

export function telegramFiltersText(filters, warehouseSummary) {
  return [
    "Flexbot filters",
    `Minimum pay: ${formatMoney(filters.minPay)}`,
    `Minimum length: ${formatDuration(filters.minDurationMinutes)}`,
    `Start window: ${timeWindowText(filters)}`,
    `Warehouses: ${warehouseSummary}`
  ].join("\n");
}

export function filtersSummary(filters, warehouseSummary) {
  return `${formatMoney(filters.minPay)}+ · ${formatDuration(filters.minDurationMinutes)}+ · ${timeWindowText(filters)} · ${warehouseSummary}`;
}

export function timeWindowText(filters) {
  const start = Number(filters.startMinutes ?? 0);
  const end = Number(filters.endMinutes ?? 1439);
  const allDay = (start <= 0 && end >= 1439) || start === end;
  if (allDay) return "Any time";
  const clock = (minutes) => {
    const normalized = ((minutes % 1440) + 1440) % 1440;
    const hour = Math.floor(normalized / 60);
    const minute = normalized % 60;
    const date = new Date(2020, 0, 1, hour, minute);
    return date.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });
  };
  if (start > end) return `${clock(start)} – ${clock(end)} next day`;
  return `${clock(start)} – ${clock(end)}`;
}

export function warehouseSummary(filters, warehouses) {
  const total = Array.isArray(warehouses) ? warehouses.length : 0;
  if (total === 0) return "No warehouses";
  const selected = Array.isArray(filters?.warehouseIDs)
    ? warehouses.filter((warehouse) => filters.warehouseIDs.includes(warehouse.id)).length
    : 0;
  if (selected >= total) return `All ${total} warehouses`;
  return `${selected} of ${total} warehouses`;
}

export function dailyDigestText(stats, date, timezoneOffsetMinutes = 0) {
  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  const label = shifted.toLocaleDateString("en-US", {
    timeZone: "UTC",
    weekday: "short",
    month: "short",
    day: "numeric"
  });
  return [
    `Flexbot daily digest · ${label}`,
    `Scans: ${stats.scans || 0}`,
    `Offers seen: ${stats.offersSeen || 0}`,
    `Matches: ${stats.matches || 0}`,
    `Blocks accepted: ${stats.secured || 0}`,
    `Estimated earnings: ${formatMoney(stats.earnings || 0)}`
  ].join("\n");
}

export function weeklySummaryText({
  weekStartLocalMs,
  thisWeek,
  previousWeek,
  goal,
  topWarehouse
}) {
  const currentStart = formatLocalDate(weekStartLocalMs);
  const currentEnd = formatLocalDate(weekStartLocalMs + 6 * 86400000);
  const previousWeekStart = weekStartLocalMs - 7 * 86400000;
  const previousStart = formatLocalDate(previousWeekStart);
  const previousEnd = formatLocalDate(previousWeekStart + 6 * 86400000);

  const scanDiff = (thisWeek.scans || 0) - (previousWeek.scans || 0);
  const acceptedDiff = (thisWeek.blocksAccepted || 0) - (previousWeek.blocksAccepted || 0);
  const earningsDiff = (thisWeek.estimatedEarnings || 0) - (previousWeek.estimatedEarnings || 0);

  const lines = [
    `Flexbot weekly summary · ${currentStart} – ${currentEnd}`,
    "",
    `This week · ${currentStart} – ${currentEnd}`,
    `Scans: ${thisWeek.scans || 0}`,
    `Blocks accepted: ${thisWeek.blocksAccepted || 0}`,
    `Estimated earnings: ${formatMoney(thisWeek.estimatedEarnings || 0)}`,
    "",
    `Previous week · ${previousStart} – ${previousEnd}`,
    `Scans: ${previousWeek.scans || 0}`,
    `Blocks accepted: ${previousWeek.blocksAccepted || 0}`,
    `Estimated earnings: ${formatMoney(previousWeek.estimatedEarnings || 0)}`,
    "",
    `Change vs previous week: scans ${signedInt(scanDiff)} · accepted ${signedInt(acceptedDiff)} · earnings ${signedMoney(earningsDiff)}`
  ];

  if (Number.isFinite(Number(goal)) && Number(goal) > 0) {
    const goalValue = Number(goal);
    const earned = Number(thisWeek.estimatedEarnings) || 0;
    const percentage = Math.min(100, Math.max(0, Math.round((earned / goalValue) * 100)));
    const remaining = Math.max(goalValue - earned, 0);
    const status = remaining > 0.005 ? `${formatMoney(remaining)} to go` : "Goal met";
    lines.push(`Weekly goal: ${formatMoney(goalValue)} · ${percentage}% reached · ${status}`);
  } else {
    lines.push("Weekly goal: Not set");
  }

  if (topWarehouse && topWarehouse.name) {
    lines.push(`Top warehouse: ${topWarehouse.name} (${formatMoney(topWarehouse.earnings || 0)})`);
  } else {
    lines.push("Top warehouse: None yet");
  }

  return lines.join("\n");
}

function formatLocalDate(ms) {
  return new Date(ms).toLocaleDateString("en-US", {
    timeZone: "UTC",
    month: "short",
    day: "numeric"
  });
}

function signedInt(value) {
  return value > 0 ? `+${value}` : `${value}`;
}

function signedMoney(value) {
  if (Math.abs(value) < 0.005) return formatMoney(0);
  return value > 0
    ? `+${formatMoney(value)}`
    : `-${formatMoney(Math.abs(value))}`;
}

export async function sendTelegramAlert(telegram, kind, offer, reason) {
  if (!telegram?.botToken || !telegram?.chatID) return;
  const text = formatAlert(kind, offer, reason);
  await sendTelegramMessage(telegram, text, true);
}

function inlineKeyboard() {
  return {
    inline_keyboard: [
      [
        { text: "Pause", callback_data: "pause" },
        { text: "Resume", callback_data: "resume" }
      ],
      [
        { text: "Snooze 15m", callback_data: "snooze:15" },
        { text: "Snooze 30m", callback_data: "snooze:30" },
        { text: "Snooze 60m", callback_data: "snooze:60" }
      ]
    ]
  };
}

export async function sendTelegramMessage(telegram, text, includeActions = false) {
  const url = `https://api.telegram.org/bot${telegram.botToken}/sendMessage`;
  const payload = {
    chat_id: telegram.chatID,
    text,
    disable_web_page_preview: true
  };
  if (includeActions) payload.reply_markup = inlineKeyboard();

  let response;
  try {
    response = await fetch(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(15000)
    });
  } catch (error) {
    throw new Error(`Couldn't reach Telegram: ${error.message}`);
  }
  if (!response.ok) {
    const body = await response.json().catch(() => null);
    throw new Error(body?.description || `Telegram request failed (HTTP ${response.status}).`);
  }
}

function formatMoney(amount, currencyCode = "USD") {
  try {
    return new Intl.NumberFormat("en-US", {
      style: "currency",
      currency: currencyCode || "USD",
      maximumFractionDigits: Math.abs(amount - Math.round(amount)) > 0.005 ? 2 : 0
    }).format(amount);
  } catch {
    return `$${Math.round(amount)}`;
  }
}

function formatDuration(minutes) {
  const safe = Math.max(0, minutes);
  const hours = Math.floor(safe / 60);
  const remainder = safe % 60;
  if (hours === 0) return `${remainder}m`;
  if (remainder === 0) return `${hours}h`;
  return `${hours}h ${remainder}m`;
}

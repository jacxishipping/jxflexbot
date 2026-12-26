const state = {
  token: sessionStorage.getItem("flexbot.worker.token") || "",
  status: null
};

const elements = Object.fromEntries(
  [
    "message", "connection-badge", "connect-panel", "pair-panel", "dashboard",
    "pairing-token", "connect-form", "pair-form", "state-value", "scans-value",
    "offers-value", "secured-value", "worker-title", "worker-message", "last-scan",
    "pause-button", "resume-button", "refresh-button", "filters-form", "session-form",
    "telegram-form", "telegram-status", "telegram-chat", "clear-telegram",
    "disconnect-button", "min-pay", "min-duration", "start-time", "end-time",
    "warehouse-ids", "interval-seconds"
  ].map((id) => [id, document.getElementById(id)])
);

elements["pairing-token"].value = state.token;
elements["connect-form"].addEventListener("submit", connect);
elements["pair-form"].addEventListener("submit", pairWorker);
elements["filters-form"].addEventListener("submit", saveFilters);
elements["session-form"].addEventListener("submit", saveSession);
elements["telegram-form"].addEventListener("submit", saveTelegram);
elements["clear-telegram"].addEventListener("click", clearTelegram);
elements["pause-button"].addEventListener("click", () => command("pause"));
elements["resume-button"].addEventListener("click", () => command("resume"));
elements["refresh-button"].addEventListener("click", refresh);
elements["disconnect-button"].addEventListener("click", disconnect);

if (state.token) {
  refresh();
}

async function connect(event) {
  event.preventDefault();
  const token = elements["pairing-token"].value.trim();
  if (token.length < 16) {
    showMessage("The pairing token must contain at least 16 characters.", "error");
    return;
  }
  state.token = token;
  sessionStorage.setItem("flexbot.worker.token", token);
  await refresh();
}

async function refresh() {
  clearMessage();
  try {
    const response = await api("GET", "/v1/status");
    elements["connect-panel"].hidden = true;
    elements["pair-panel"].hidden = true;
    elements.dashboard.hidden = false;
    state.status = response.status;
    renderStatus(response.status);
  } catch (error) {
    if (error.unpaired) {
      elements["connect-panel"].hidden = true;
      elements["pair-panel"].hidden = false;
      elements.dashboard.hidden = true;
      setBadge("Not paired", "warning");
      return;
    }
    setBadge("Not connected", "bad");
    showMessage(error.message, "error");
  }
}

async function pairWorker(event) {
  event.preventDefault();
  const data = new FormData(event.currentTarget);
  await withBusy(event.currentTarget, async () => {
    const payload = {
      token: state.token,
      session: sessionFrom(data),
      filters: filtersFrom(data),
      warehouses: warehousesFrom(data.get("warehouseIDs")),
      telegram: null,
      telegramOffset: 0,
      timezoneOffsetMinutes: -new Date().getTimezoneOffset(),
      intervalSeconds: 2
    };
    const response = await api("POST", "/v1/pair", payload, false);
    state.status = response.status;
    elements["pair-panel"].hidden = true;
    elements.dashboard.hidden = false;
    renderStatus(response.status);
    showMessage("Worker paired and hunting.", "success");
    event.currentTarget.reset();
  });
}

async function saveFilters(event) {
  event.preventDefault();
  const data = new FormData(event.currentTarget);
  await withBusy(event.currentTarget, async () => {
    await api("PUT", "/v1/config", {
      filters: filtersFrom(data),
      warehouses: warehousesFrom(data.get("warehouseIDs")),
      timezoneOffsetMinutes: -new Date().getTimezoneOffset(),
      intervalSeconds: Number(data.get("intervalSeconds"))
    });
    await refresh();
    showMessage("Hunting settings saved.", "success");
  });
}

async function saveSession(event) {
  event.preventDefault();
  const data = new FormData(event.currentTarget);
  await withBusy(event.currentTarget, async () => {
    await api("PUT", "/v1/config", { session: sessionFrom(data) });
    await refresh();
    showMessage("Amazon session saved.", "success");
    event.currentTarget.reset();
  });
}

async function saveTelegram(event) {
  event.preventDefault();
  const data = new FormData(event.currentTarget);
  const botToken = String(data.get("botToken") || "").trim();
  const chatID = String(data.get("chatID") || "").trim();
  if (!botToken && !state.status?.telegramConfigured) {
    showMessage("Enter a bot token to configure Telegram.", "error");
    return;
  }
  await withBusy(event.currentTarget, async () => {
    await api("PUT", "/v1/config", {
      telegram: botToken
        ? { botToken, chatID }
        : { chatID }
    });
    await refresh();
    showMessage("Telegram settings saved.", "success");
    event.currentTarget.elements.botToken.value = "";
  });
}

async function clearTelegram() {
  await run("Removing Telegram…", async () => {
    await api("PUT", "/v1/config", { telegram: null });
    await refresh();
    showMessage("Telegram removed from the worker.", "success");
  });
}

async function command(action) {
  await run(`${action === "pause" ? "Pausing" : "Resuming"} worker…`, async () => {
    const response = await api("POST", `/v1/${action}`);
    state.status = response.status;
    renderStatus(response.status);
  });
}

async function disconnect() {
  if (!window.confirm("Disconnect the worker and clear its stored session and settings?")) return;
  await run("Disconnecting…", async () => {
    await api("DELETE", "/v1/pair");
    state.token = "";
    sessionStorage.removeItem("flexbot.worker.token");
    elements["pairing-token"].value = "";
    elements.dashboard.hidden = true;
    elements["connect-panel"].hidden = false;
    setBadge("Not connected", "neutral");
    showMessage("Worker disconnected.", "success");
  });
}

async function api(method, path, body, includeAuth = true) {
  const headers = { Accept: "application/json" };
  if (includeAuth && state.token) headers.Authorization = `Bearer ${state.token}`;
  if (body !== undefined) headers["Content-Type"] = "application/json";
  const response = await fetch(path, {
    method,
    headers,
    body: body === undefined ? undefined : JSON.stringify(body),
    cache: "no-store"
  });
  let payload = {};
  try { payload = await response.json(); } catch { /* handled below */ }
  if (!response.ok) {
    const error = new Error(payload.error || `Request failed (HTTP ${response.status}).`);
    error.unpaired = response.status === 401 && String(payload.error).toLowerCase().includes("not paired");
    throw error;
  }
  return payload;
}

function filtersFrom(data) {
  return {
    minPay: Number(data.get("minPay")),
    minDurationMinutes: Number(data.get("minDurationMinutes")),
    startMinutes: timeToMinutes(data.get("startTime")),
    endMinutes: timeToMinutes(data.get("endTime")),
    warehouseIDs: String(data.get("warehouseIDs") || "").split(",").map((id) => id.trim()).filter(Boolean)
  };
}

function sessionFrom(data) {
  return {
    accessToken: String(data.get("accessToken") || "").trim(),
    refreshToken: String(data.get("refreshToken") || "").trim(),
    cookieHeader: String(data.get("cookieHeader") || "").trim(),
    instanceId: String(data.get("instanceId") || "").trim(),
    connectedAt: new Date().toISOString()
  };
}

function warehousesFrom(raw) {
  return String(raw || "").split(",").map((id) => id.trim()).filter(Boolean).map((id) => ({ id, name: id }));
}

function renderStatus(status) {
  elements["state-value"].textContent = titleCase(status.state);
  elements["scans-value"].textContent = status.scansToday;
  elements["offers-value"].textContent = status.offersSeenToday;
  elements["secured-value"].textContent = status.securedToday;
  elements["worker-title"].textContent = status.isScanning ? "Scanning for blocks" : titleCase(status.state);
  elements["worker-message"].textContent = status.message
    || (status.hasSession ? "Amazon session connected." : "No Amazon session connected.");
  elements["last-scan"].textContent = `Last scan: ${formatDate(status.lastScanAt)} · Next: ${formatDate(status.nextScanAt)}`;
  elements["pause-button"].disabled = status.isPaused;
  elements["resume-button"].disabled = !status.isPaused;
  setBadge(status.isPaused ? "Paused" : status.isScanning ? "Hunting" : "Connected", status.isPaused ? "warning" : "good");

  if (status.filters) {
    elements["min-pay"].value = status.filters.minPay;
    elements["min-duration"].value = status.filters.minDurationMinutes;
    elements["start-time"].value = minutesToTime(status.filters.startMinutes);
    elements["end-time"].value = minutesToTime(status.filters.endMinutes);
    elements["warehouse-ids"].value = status.filters.warehouseIDs.join(", ");
  }
  if (status.warehouses?.length) {
    elements["warehouse-ids"].value = status.warehouses.map((warehouse) => warehouse.id).join(", ");
  }
  elements["interval-seconds"].value = status.intervalSeconds || 2;
  elements["telegram-chat"].value = status.telegramChatID || "";
  elements["telegram-status"].textContent = status.telegramConfigured
    ? `Configured for chat ${status.telegramChatID || "(not set)"}.`
    : "Not configured.";
}

function setBadge(text, tone) {
  elements["connection-badge"].textContent = text;
  elements["connection-badge"].className = `badge ${tone}`;
}

async function withBusy(form, operation) {
  const button = form.querySelector('button[type="submit"]');
  if (button) button.disabled = true;
  try {
    await operation();
  } catch (error) {
    showMessage(error.message, "error");
  } finally {
    if (button) button.disabled = false;
  }
}

async function run(label, operation) {
  clearMessage();
  showMessage(label);
  try {
    await operation();
    if (elements.message.textContent === label) {
      clearMessage();
    }
  } catch (error) {
    showMessage(error.message, "error");
  }
}

function showMessage(text, kind = "") {
  elements.message.textContent = text;
  elements.message.className = `message ${kind}`.trim();
  elements.message.hidden = false;
}

function clearMessage() {
  elements.message.hidden = true;
  elements.message.textContent = "";
}

function timeToMinutes(value) {
  const [hours, minutes] = String(value).split(":").map(Number);
  return hours * 60 + minutes;
}

function minutesToTime(value) {
  const safe = Math.max(0, Math.min(1439, Number(value) || 0));
  return `${String(Math.floor(safe / 60)).padStart(2, "0")}:${String(safe % 60).padStart(2, "0")}`;
}

function titleCase(value) {
  return String(value || "unknown").replaceAll("_", " ").replace(/\b\w/g, (letter) => letter.toUpperCase());
}

function formatDate(value) {
  if (!value) return "not available";
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? "not available" : date.toLocaleString();
}

// Amazon Flex capacity API calls used by the always-on worker.

const FLEX_BASE_URL = "https://flex-capacity-na.amazon.com";
const TOKEN_URL = "https://api.amazon.com/auth/token";
const REQUEST_TIMEOUT_MS = 20000;

export class FlexError extends Error {
  constructor(kind, message) {
    super(message);
    this.kind = kind;
  }
}

export function epochSeconds(value) {
  return value > 10_000_000_000 ? value / 1000 : value;
}

export function mapOffers(rawOffers, warehouseNames, now = new Date()) {
  return (rawOffers || []).flatMap((raw) => {
    if (!raw || typeof raw.offerId !== "string" || typeof raw.serviceAreaId !== "string") {
      return [];
    }
    const start = new Date(epochSeconds(Number(raw.startTime)) * 1000);
    const end = new Date(epochSeconds(Number(raw.endTime)) * 1000);
    const pay = Number(raw.rateInfo?.priceAmount ?? 0);
    if (!Number.isFinite(pay) || pay <= 0 || !Number.isFinite(start.getTime()) || end <= start) {
      return [];
    }
    const warehouseName = warehouseNames.get(raw.serviceAreaId) || `Warehouse ${raw.serviceAreaId.slice(0, 6)}`;
    return [{
      offerId: raw.offerId,
      warehouseId: raw.serviceAreaId,
      warehouseName,
      locationDetail: locationDetail(raw.startingLocation),
      pay,
      currencyCode: raw.rateInfo?.currency || "USD",
      startTime: start.toISOString(),
      endTime: end.toISOString(),
      isSurge: Boolean(raw.rateInfo?.isSurge),
      receivedAt: now.toISOString(),
      source: "live"
    }];
  });
}

function locationDetail(location) {
  if (!location) return null;
  const name = typeof location.startingLocationName === "string"
    ? location.startingLocationName.trim()
    : "";
  if (name) return name;
  const address = location.address;
  if (!address) return null;
  const parts = [address.address1, address.city, address.state]
    .map((part) => (typeof part === "string" ? part.trim() : ""))
    .filter(Boolean);
  return parts.length ? parts.join(", ") : null;
}

export function matchOffer(offer, filters, timezoneOffsetMinutes = 0) {
  const startTime = new Date(offer.startTime);
  const endTime = new Date(offer.endTime);
  const durationMinutes = Math.max(1, Math.round((endTime - startTime) / 60000));

  const selected = Array.isArray(filters.warehouseIDs) ? filters.warehouseIDs : [];
  if (selected.length > 0 && !selected.includes(offer.warehouseId)) {
    return { matched: false, reason: "Warehouse not selected" };
  }
  if (Number(offer.pay) + 0.005 < Number(filters.minPay)) {
    return { matched: false, reason: `Below ${formatMoney(filters.minPay, offer.currencyCode)} minimum` };
  }
  if (Number(filters.minDurationMinutes) > 0 && durationMinutes < Number(filters.minDurationMinutes)) {
    return { matched: false, reason: `Shorter than ${formatDuration(filters.minDurationMinutes)}` };
  }
  if (!allowsStart(startTime, filters, timezoneOffsetMinutes)) {
    return { matched: false, reason: "Starts outside your time window" };
  }
  return { matched: true, reason: "Meets every filter" };
}

export function allowsStart(date, filters, timezoneOffsetMinutes = 0) {
  const startMinutes = Number(filters.startMinutes ?? 0);
  const endMinutes = Number(filters.endMinutes ?? 1439);
  const isAllDay = (startMinutes <= 0 && endMinutes >= 1439) || startMinutes === endMinutes;
  if (isAllDay) return true;

  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  const minuteOfDay = shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
  if (startMinutes > endMinutes) {
    return minuteOfDay >= startMinutes || minuteOfDay <= endMinutes;
  }
  return minuteOfDay >= startMinutes && minuteOfDay <= endMinutes;
}

export function dayKey(date, timezoneOffsetMinutes = 0) {
  return new Date(date.getTime() + timezoneOffsetMinutes * 60000).toISOString().slice(0, 10);
}

function amzDate() {
  return new Date().toISOString().replace(/[-:]/g, "").replace(/\.\d{3}Z$/, "Z");
}

function flexHeaders(session) {
  const headers = {
    Accept: "application/json",
    "Content-Type": "application/json",
    "x-amz-access-token": session.accessToken,
    Authorization:
      "RABBIT3-HMAC-SHA256 SignedHeaders=x-amz-access-token;x-amz-date, Signature=b778357e794133e55c5c4d02a424dceeda48c20c88b607f1135c3a7e24c5b57d",
    "X-Amz-Date": amzDate(),
    "x-flex-instance-id": session.instanceId,
    "Accept-Language": "en-US",
    "User-Agent": "iOS/16.1 (iPhone Darwin) Model/iPhone Platform/iPhone14,2 RabbitiOS/2.120.1"
  };
  if (session.cookieHeader) headers.Cookie = session.cookieHeader;
  return headers;
}

async function flexFetch(path, { method = "GET", body, session, kind = "generic" } = {}) {
  let response;
  try {
    response = await fetch(`${FLEX_BASE_URL}${path}`, {
      method,
      headers: flexHeaders(session),
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS)
    });
  } catch (error) {
    throw new FlexError("network", networkMessage(error));
  }

  if (response.status >= 200 && response.status < 300) {
    return await response.text();
  }
  if (response.status >= 300 && response.status < 400) {
    throw new FlexError("verification_required", "Amazon asked for a verification challenge.");
  }
  if (response.status === 401 || response.status === 403) {
    throw new FlexError("unauthorized", "Amazon session expired.");
  }
  if (response.status === 429) {
    throw new FlexError("rate_limited", "Amazon is rate limiting scans.");
  }
  if (response.status === 400) {
    throw new FlexError(kind === "accept" ? "offer_unavailable" : "rate_limited", "Amazon rejected the request.");
  }
  if (response.status === 498) {
    throw new FlexError("verification_required", "Amazon asked for a verification challenge.");
  }
  const text = await response.text().catch(() => "");
  let message = `Amazon Flex request failed (HTTP ${response.status}).`;
  try {
    const json = JSON.parse(text);
    if (typeof json.message === "string" && json.message) message = json.message;
    else if (typeof json.error === "string" && json.error) message = json.error;
  } catch {
    // Keep the status-based message.
  }
  throw new FlexError("server", message);
}

function networkMessage(error) {
  if (error?.name === "TimeoutError" || error?.name === "AbortError") {
    return "Amazon took too long to respond.";
  }
  return "No connection to Amazon Flex.";
}

export async function fetchOffers(session, filters, warehouses) {
  const serviceAreaIds = warehouses.map((warehouse) => warehouse.id);
  const body = {
    apiVersion: "V2",
    filters: {
      serviceAreaFilter: [...(filters.warehouseIDs || [])].sort(),
      timeFilter: { startTime: "00:00", endTime: "23:59" }
    },
    serviceAreaIds
  };
  const text = await flexFetch("/GetOffersForProviderPost", {
    method: "POST",
    body,
    session,
    kind: "offers"
  });
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new FlexError("server", "Amazon sent a response Flexbot couldn't read.");
  }
  const names = new Map(warehouses.map((warehouse) => [warehouse.id, warehouse.name]));
  return mapOffers(json.offerList, names);
}

export async function acceptOffer(session, offerId) {
  await flexFetch("/AcceptOffer", {
    method: "POST",
    body: { offerId },
    session,
    kind: "accept"
  });
}

export async function refreshSession(session) {
  const payload = {
    app_name: "com.amazon.rabbit",
    app_version: "303338310",
    source_token_type: "refresh_token",
    source_token: session.refreshToken,
    requested_token_type: "access_token"
  };
  let response;
  try {
    response = await fetch(TOKEN_URL, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-amzn-identity-auth-domain": "api.amazon.com",
        "User-Agent": "Dalvik/2.1.0 (Linux; U; Android 10; Pixel 2 Build/OPM1.171019.021)"
      },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(REQUEST_TIMEOUT_MS)
    });
  } catch (error) {
    throw new FlexError("network", networkMessage(error));
  }
  if (response.ok) {
    let json;
    try {
      json = await response.json();
    } catch {
      throw new FlexError("server", "Amazon sent an unexpected sign-in response.");
    }
    if (typeof json.access_token === "string" && json.access_token) {
      return { ...session, accessToken: json.access_token };
    }
  }
  if (response.status >= 400 && response.status < 500) {
    throw new FlexError("session_expired", "Amazon session expired. Reconnect in Flexbot Settings.");
  }
  throw new FlexError("server", "Amazon couldn't refresh the session right now.");
}

export function formatAlert(kind, offer, reason) {
  const start = new Date(offer.startTime);
  const end = new Date(offer.endTime);
  const durationMinutes = Math.max(1, Math.round((end - start) / 60000));
  const titles = {
    matched: "Matching block found",
    accepted: "Block secured",
    missed: "Matching block missed"
  };
  const footers = {
    matched: "Accepting it now…",
    accepted: "Your block is locked in.",
    missed: "Flexbot keeps hunting for the next match."
  };
  const payText = formatMoney(offer.pay, offer.currencyCode);
  const hourlyText = formatMoney(offer.pay / (durationMinutes / 60), offer.currencyCode);
  const lines = [
    `Flexbot · ${titles[kind] || kind}`,
    `Pay: ${payText} (${hourlyText}/hr)`,
    `Duration: ${formatDuration(durationMinutes)}`,
    `Warehouse: ${offer.warehouseName}`,
    `Start: ${formatOfferDate(start, end)}`
  ];
  if (typeof reason === "string" && reason.trim()) {
    lines.push(`Reason: ${reason.trim()}`);
  }
  if (footers[kind]) {
    lines.push("", footers[kind]);
  }
  return lines.join("\n");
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

function formatOfferDate(start, end) {
  const date = start.toLocaleDateString("en-US", { weekday: "long", month: "short", day: "numeric" });
  const time = `${start.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" })} – ${end.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" })}`;
  return `${date} · ${time}`;
}

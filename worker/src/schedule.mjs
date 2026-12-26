// Weekly scanning windows, quiet hours and daily digest helpers for the worker.

export function normalizeDay(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  return {
    isEnabled: source.isEnabled !== false,
    startMinutes: clampMinutes(source.startMinutes, 6 * 60),
    endMinutes: clampMinutes(source.endMinutes, 22 * 60),
    quietHoursEnabled: Boolean(source.quietHoursEnabled),
    quietStartMinutes: clampMinutes(source.quietStartMinutes, 22 * 60),
    quietEndMinutes: clampMinutes(source.quietEndMinutes, 6 * 60)
  };
}

export function normalizeSchedule(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  return {
    isEnabled: Boolean(source.isEnabled),
    weekday: normalizeDay(source.weekday),
    weekend: normalizeDay(source.weekend),
    dailyDigestEnabled: source.dailyDigestEnabled !== false,
    dailyDigestMinutes: clampMinutes(source.dailyDigestMinutes, 21 * 60)
  };
}

export function scheduleEvaluation(schedule, date, timezoneOffsetMinutes = 0) {
  if (!schedule || !schedule.isEnabled) {
    return { allowed: true, reason: null };
  }
  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  const day = shifted.getUTCDay();
  const profile = (day === 0 || day === 6) ? schedule.weekend : schedule.weekday;
  if (!profile || !profile.isEnabled) {
    return { allowed: false, reason: "No scanning scheduled for these days." };
  }
  const minute = shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
  if (!minuteInRange(minute, profile.startMinutes, profile.endMinutes)) {
    return { allowed: false, reason: "Outside your scanning window." };
  }
  if (profile.quietHoursEnabled &&
      minuteInRange(minute, profile.quietStartMinutes, profile.quietEndMinutes)) {
    return { allowed: false, reason: "Quiet hours are on." };
  }
  return { allowed: true, reason: null };
}

export function nextAllowedStart(schedule, date, timezoneOffsetMinutes = 0) {
  if (!schedule || !schedule.isEnabled) return new Date(date.getTime());
  const start = new Date(date.getTime());
  start.setUTCSeconds(0, 0);
  if (start < date) start.setUTCMinutes(start.getUTCMinutes() + 1);
  for (let offset = 0; offset <= 8 * 24 * 60; offset += 1) {
    const candidate = new Date(start.getTime() + offset * 60000);
    if (scheduleEvaluation(schedule, candidate, timezoneOffsetMinutes).allowed) {
      return candidate;
    }
  }
  return null;
}

export function localMinuteOfDay(date, timezoneOffsetMinutes = 0) {
  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  return shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
}

export function localDayKey(date, timezoneOffsetMinutes = 0) {
  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  return shifted.toISOString().slice(0, 10);
}

export function formatLocalTime(date, timezoneOffsetMinutes = 0) {
  if (!(date instanceof Date) || Number.isNaN(date.getTime())) return "";
  const shifted = new Date(date.getTime() + timezoneOffsetMinutes * 60000);
  return shifted.toLocaleTimeString("en-US", {
    timeZone: "UTC",
    hour: "numeric",
    minute: "2-digit"
  });
}

function minuteInRange(minute, start, end) {
  const safeStart = ((Number(start) || 0) % 1440 + 1440) % 1440;
  const safeEnd = ((Number(end) || 0) % 1440 + 1440) % 1440;
  if (safeStart === safeEnd) return true;
  if (safeStart < safeEnd) return minute >= safeStart && minute < safeEnd;
  return minute >= safeStart || minute < safeEnd;
}

function clampMinutes(value, fallback) {
  const number = Number(value);
  if (!Number.isFinite(number)) return fallback;
  return Math.max(0, Math.min(1439, Math.round(number)));
}

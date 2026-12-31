// Weekly scanning windows, quiet hours and daily digest helpers for the worker.

export function normalizeWindow(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  return {
    startMinutes: clampMinutes(source.startMinutes, 6 * 60),
    endMinutes: clampMinutes(source.endMinutes, 22 * 60)
  };
}

export function normalizeDay(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  let windows;
  if (Array.isArray(source.windows)) {
    windows = source.windows.map(normalizeWindow);
  } else {
    // Migrate the previous single-window shape.
    windows = [{
      startMinutes: clampMinutes(source.startMinutes, 6 * 60),
      endMinutes: clampMinutes(source.endMinutes, 22 * 60)
    }];
  }
  return {
    isEnabled: source.isEnabled !== false,
    windows,
    quietHoursEnabled: Boolean(source.quietHoursEnabled),
    quietStartMinutes: clampMinutes(source.quietStartMinutes, 22 * 60),
    quietEndMinutes: clampMinutes(source.quietEndMinutes, 6 * 60)
  };
}

export function normalizeSchedule(raw) {
  const source = raw && typeof raw === "object" ? raw : {};
  const weeklyRaw = source.weeklySummary && typeof source.weeklySummary === "object"
    ? source.weeklySummary
    : null;
  return {
    isEnabled: Boolean(source.isEnabled),
    weekday: normalizeDay(source.weekday),
    weekend: normalizeDay(source.weekend),
    dailyDigestEnabled: source.dailyDigestEnabled !== false,
    dailyDigestMinutes: clampMinutes(source.dailyDigestMinutes, 21 * 60),
    weeklySummary: weeklyRaw
      ? {
          weekday: clampWeekday(weeklyRaw.weekday, 2),
          minutes: clampMinutes(weeklyRaw.minutes, 9 * 60)
        }
      : null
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
  const normalizedProfile = normalizeDay(profile);
  if (normalizedProfile.windows.length === 0) {
    return { allowed: false, reason: "No scanning windows are set." };
  }
  const minute = shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
  const scanIntervals = mergedScanIntervals(normalizedProfile);
  const effective = effectiveScanIntervals(normalizedProfile);
  if (effective.some((interval) => minute >= interval.start && minute < interval.end)) {
    return { allowed: true, reason: null };
  }
  if (scanIntervals.some((interval) => minute >= interval.start && minute < interval.end)) {
    const quiet = mergedQuietIntervals(normalizedProfile);
    if (quiet.some((interval) => minute >= interval.start && minute < interval.end)) {
      return { allowed: false, reason: "Quiet hours are on." };
    }
  }
  return { allowed: false, reason: "Outside your scanning windows." };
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

function mergedScanIntervals(day) {
  const intervals = [];
  for (const window of day.windows || []) {
    intervals.push(...windowIntervals(window.startMinutes, window.endMinutes));
  }
  return mergeIntervals(intervals);
}

function mergedQuietIntervals(day) {
  if (!day.quietHoursEnabled) return [];
  return mergeIntervals(windowIntervals(day.quietStartMinutes, day.quietEndMinutes));
}

function effectiveScanIntervals(day) {
  const scan = mergedScanIntervals(day);
  const quiet = mergedQuietIntervals(day);
  if (quiet.length === 0) return scan;
  return subtractIntervals(quiet, scan);
}

function windowIntervals(start, end) {
  const safeStart = ((Number(start) || 0) % 1440 + 1440) % 1440;
  const safeEnd = ((Number(end) || 0) % 1440 + 1440) % 1440;
  if (safeStart === safeEnd) return [{ start: 0, end: 1440 }];
  if (safeStart < safeEnd) return [{ start: safeStart, end: safeEnd }];
  const result = [{ start: safeStart, end: 1440 }];
  if (safeEnd > 0) result.push({ start: 0, end: safeEnd });
  return result;
}

function mergeIntervals(intervals) {
  const sorted = intervals
    .filter((interval) => interval.end > interval.start)
    .sort((a, b) => a.start - b.start || a.end - b.end);
  const merged = [];
  for (const interval of sorted) {
    const last = merged[merged.length - 1];
    if (last && interval.start <= last.end) {
      last.end = Math.max(last.end, interval.end);
    } else {
      merged.push({ start: interval.start, end: interval.end });
    }
  }
  return merged;
}

function subtractIntervals(quiet, scan) {
  const result = [];
  const sortedQuiet = [...quiet].sort((a, b) => a.start - b.start);
  for (const interval of scan) {
    let cursor = interval.start;
    for (const block of sortedQuiet) {
      if (block.end <= cursor) continue;
      if (block.start >= interval.end) break;
      if (block.start > cursor) {
        result.push({ start: cursor, end: Math.min(block.start, interval.end) });
      }
      cursor = Math.max(cursor, block.end);
      if (cursor >= interval.end) break;
    }
    if (cursor < interval.end) {
      result.push({ start: cursor, end: interval.end });
    }
  }
  return result.filter((interval) => interval.end > interval.start);
}

function clampMinutes(value, fallback) {
  const number = Number(value);
  if (!Number.isFinite(number)) return fallback;
  return Math.max(0, Math.min(1439, Math.round(number)));
}

function clampWeekday(value, fallback) {
  const number = Number(value);
  if (!Number.isFinite(number)) return fallback;
  const rounded = Math.round(number);
  return rounded >= 1 && rounded <= 7 ? rounded : fallback;
}

const MONTHS_FULL = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const MONTHS_SHORT = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const WEEKDAYS_FULL = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];

export const WEEKDAY_HEADERS_MON_START = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

export const IST_TIME_ZONE = 'Asia/Kolkata';
const IST_OFFSET_MS = 330 * 60 * 1000; // UTC+05:30

function getIstComponents(instant: Date | string): {
  year: number;
  month: number; // 1..12
  day: number;
  hours: number;
  minutes: number;
  seconds: number;
  ms: number;
} {
  const d = typeof instant === 'string' ? new Date(instant) : instant;
  const ms = Number.isNaN(d.getTime()) ? Date.now() : d.getTime();
  const shifted = new Date(ms + IST_OFFSET_MS);
  return {
    year: shifted.getUTCFullYear(),
    month: shifted.getUTCMonth() + 1,
    day: shifted.getUTCDate(),
    hours: shifted.getUTCHours(),
    minutes: shifted.getUTCMinutes(),
    seconds: shifted.getUTCSeconds(),
    ms: shifted.getUTCMilliseconds(),
  };
}

/** Returns a local-field Date object representing current wall-clock time in IST (UTC+05:30). */
export function nowIst(): Date {
  const p = getIstComponents(new Date());
  return new Date(p.year, p.month - 1, p.day, p.hours, p.minutes, p.seconds, p.ms);
}

/** Returns midnight calendar Date for today in IST (`Asia/Kolkata`). */
export function todayIst(): Date {
  const p = getIstComponents(new Date());
  return new Date(p.year, p.month - 1, p.day);
}

/** Alias kept for compatibility — strictly resolves to today in IST (`Asia/Kolkata`). */
export function todayLocal(): Date {
  return todayIst();
}

/** Converts any instant (ISO UTC string or Date) strictly into its `YYYY-MM-DD` IST date key. */
export function toIstDateKey(isoOrDate: string | Date): string {
  const p = getIstComponents(isoOrDate);
  const y = String(p.year).padStart(4, '0');
  const m = String(p.month).padStart(2, '0');
  const d = String(p.day).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

/** Formats an instant as ISO-8601 with explicit `+05:30` IST offset. */
export function toIstIsoString(isoOrDate: string | Date = new Date()): string {
  const p = getIstComponents(isoOrDate);
  const y = String(p.year).padStart(4, '0');
  const m = String(p.month).padStart(2, '0');
  const d = String(p.day).padStart(2, '0');
  const hh = String(p.hours).padStart(2, '0');
  const mm = String(p.minutes).padStart(2, '0');
  const ss = String(p.seconds).padStart(2, '0');
  const ms = String(p.ms).padStart(3, '0');
  return `${y}-${m}-${d}T${hh}:${mm}:${ss}.${ms}+05:30`;
}

export function toDateKey(date: Date): string {
  const y = String(date.getFullYear()).padStart(4, '0');
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const d = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

export function fromDateKey(dateKey: string): Date {
  const parts = dateKey.trim().split('-').map((p) => Number(p));
  if (parts.length !== 3 || parts.some((n) => Number.isNaN(n))) {
    return todayIst();
  }
  return new Date(parts[0], parts[1] - 1, parts[2]);
}

export function normalizeDate(date: Date): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate());
}

export function addDays(date: Date, delta: number): Date {
  return new Date(date.getFullYear(), date.getMonth(), date.getDate() + delta);
}

export function toMonthKey(date: Date): string {
  const y = String(date.getFullYear()).padStart(4, '0');
  const m = String(date.getMonth() + 1).padStart(2, '0');
  return `${y}-${m}`;
}

export function formatReadableDate(date: Date): string {
  const w = WEEKDAYS_FULL[date.getDay()];
  const m = MONTHS_FULL[date.getMonth()];
  return `${w}, ${m} ${date.getDate()}, ${date.getFullYear()}`;
}

export function formatShortDate(date: Date): string {
  const m = MONTHS_SHORT[date.getMonth()];
  return `${m} ${date.getDate()}, ${date.getFullYear()}`;
}

export function formatMonthYear(date: Date): string {
  return `${MONTHS_FULL[date.getMonth()]} ${date.getFullYear()}`;
}

export function formatMonthShort(date: Date): string {
  return `${MONTHS_SHORT[date.getMonth()]} '${String(date.getFullYear()).slice(-2)}`;
}

/** Formats any instant strictly in IST (`Dec 8, 2026 • 00:30 IST`). */
export function formatIstDateTime(isoOrDate: string | Date): string {
  const d = typeof isoOrDate === 'string' ? new Date(isoOrDate) : isoOrDate;
  if (Number.isNaN(d.getTime())) return '';
  const p = getIstComponents(d);
  const hh = String(p.hours).padStart(2, '0');
  const mm = String(p.minutes).padStart(2, '0');
  const month = MONTHS_SHORT[p.month - 1];
  return `${month} ${p.day}, ${p.year} • ${hh}:${mm} IST`;
}

export function formatDateTimeShort(isoOrDate: string | Date): string {
  return formatIstDateTime(isoOrDate);
}

export function isSameLocalDate(a: Date, b: Date): boolean {
  return (
    a.getFullYear() === b.getFullYear() &&
    a.getMonth() === b.getMonth() &&
    a.getDate() === b.getDate()
  );
}

/**
 * Generates 42 calendar cells (6 rows x 7 cols) starting on Monday,
 * matching `MonthlyCalendarGrid` in Flutter.
 */
export function buildMonthGridCells(year: number, monthIndex0: number): Date[] {
  const firstOfMonth = new Date(year, monthIndex0, 1);
  const jsDay = firstOfMonth.getDay(); // 0 Sun..6 Sat
  const mondayBasedOffset = (jsDay + 6) % 7; // Mon=0..Sun=6
  const start = new Date(year, monthIndex0, 1 - mondayBasedOffset);
  const cells: Date[] = [];
  for (let i = 0; i < 42; i++) {
    cells.push(new Date(start.getFullYear(), start.getMonth(), start.getDate() + i));
  }
  return cells;
}

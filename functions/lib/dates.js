/** All day, week and month boundaries are UTC so every player shares one clock. */
export function dayKey(ms) {
  return new Date(ms).toISOString().slice(0, 10);
}

export function monthKey(ms) {
  return new Date(ms).toISOString().slice(0, 7);
}

/** ISO-8601 week, e.g. 2026-W52. The year is the year of that week's Thursday. */
export function weekKey(ms) {
  const d = new Date(ms);
  const date = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const day = date.getUTCDay() || 7;
  date.setUTCDate(date.getUTCDate() + 4 - day);
  const yearStart = Date.UTC(date.getUTCFullYear(), 0, 1);
  const week = Math.ceil(((date.getTime() - yearStart) / 86400000 + 1) / 7);
  return `${date.getUTCFullYear()}-W${String(week).padStart(2, '0')}`;
}

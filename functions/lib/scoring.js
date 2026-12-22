/** Pure scoring rules. No Firebase imports, so they are unit tested directly. */

export const BASE_POINTS = { easy: 10, medium: 15, hard: 20 };
export const MAX_SPEED_BONUS = 5;
/** Network allowance before a late answer counts as timed out. */
export const LATE_GRACE_MS = 3000;
export const COMPLETION_XP = 10;
export const HIGH_SCORE_XP = 10;
export const PERFECT_XP = 25;
export const STREAK_XP_PER_DAY = 5;
export const STREAK_XP_CAP_DAYS = 7;
/** Repeats of a finished quiz earn a quarter, so XP cannot be farmed. */
export const REPLAY_FACTOR = 0.25;

/** XP needed to reach `level`: 0, 100, 300, 600, 1000... */
export function xpForLevel(level) {
  return 50 * level * (level - 1);
}

export function levelForXp(xp) {
  let level = 1;
  while (xpForLevel(level + 1) <= xp) level += 1;
  return level;
}

export function scoreAnswer({ correct, difficulty, elapsedMs, limitMs }) {
  if (!correct) return 0;
  const remaining = Math.max(0, Math.min(1, 1 - elapsedMs / limitMs));
  return (BASE_POINTS[difficulty] ?? BASE_POINTS.easy) + Math.round(MAX_SPEED_BONUS * remaining);
}

/** Streak after activity on `today`; `isNewDay` is false for the 2nd+ quiz of a day. */
export function nextStreak({ streak, lastActiveDate, today, yesterday }) {
  if (lastActiveDate === today) return { streak: Math.max(1, streak), isNewDay: false };
  return { streak: lastActiveDate === yesterday ? streak + 1 : 1, isNewDay: true };
}

export function computeXp({ points, correct, total, isReplay, dailyBonus, streak, isNewDay }) {
  const percent = total === 0 ? 0 : (correct / total) * 100;
  const parts = {
    answers: points,
    completion: COMPLETION_XP,
    highScore: percent >= 80 ? HIGH_SCORE_XP : 0,
    perfect: total > 0 && correct === total ? PERFECT_XP : 0,
  };
  if (isReplay) {
    for (const key of Object.keys(parts)) parts[key] = Math.floor(parts[key] * REPLAY_FACTOR);
  }
  parts.daily = dailyBonus;
  parts.streak = isNewDay ? Math.min(streak, STREAK_XP_CAP_DAYS) * STREAK_XP_PER_DAY : 0;
  // An all-wrong run earns nothing for simply tapping through.
  if (correct === 0) for (const key of Object.keys(parts)) parts[key] = 0;
  return { total: Object.values(parts).reduce((a, b) => a + b, 0), parts };
}

/** Fisher-Yates on a copy; `random` is injectable for tests. */
export function shuffle(items, random = Math.random) {
  const copy = [...items];
  for (let i = copy.length - 1; i > 0; i -= 1) {
    const j = Math.floor(random() * (i + 1));
    [copy[i], copy[j]] = [copy[j], copy[i]];
  }
  return copy;
}

/** Small deterministic generator, so a given date always yields the same challenge. */
export function seededRandom(text) {
  let h = 2166136261;
  for (const ch of text) h = Math.imul(h ^ ch.codePointAt(0), 16777619);
  return () => {
    h = Math.imul(h ^ (h >>> 15), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    h ^= h >>> 16;
    return (h >>> 0) / 4294967296;
  };
}

/** Highest score wins; equal scores share the win. Nobody wins with zero points or alone. */
export function roomWinners(players) {
  const entries = Object.entries(players);
  if (entries.length < 2) return [];
  const best = Math.max(...entries.map(([, p]) => p.score));
  return best <= 0 ? [] : entries.filter(([, p]) => p.score === best).map(([uid]) => uid);
}

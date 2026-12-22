import assert from 'node:assert/strict';
import { test } from 'node:test';
import { ACHIEVEMENTS, newAchievements } from '../../lib/achievements.js';
import { dayKey, monthKey, weekKey } from '../../lib/dates.js';
import {
  computeXp, levelForXp, nextStreak, roomWinners, scoreAnswer, seededRandom, shuffle, xpForLevel,
} from '../../lib/scoring.js';
import { buildSeed } from '../../seed/build.js';
import { CATEGORIES, QUIZZES } from '../../seed/content.js';

test('level thresholds (shared vectors with test/domain_test.dart)', () => {
  for (const [xp, level] of [[0, 1], [99, 1], [100, 2], [299, 2], [300, 3], [600, 4], [1000, 5], [4499, 9], [4500, 10]]) {
    assert.equal(levelForXp(xp), level, `xp ${xp}`);
  }
  assert.equal(xpForLevel(10), 4500);
});

test('answers score by difficulty and speed, wrong answers score zero', () => {
  const at = (elapsedMs, difficulty = 'medium') => scoreAnswer({ correct: true, difficulty, elapsedMs, limitMs: 20000 });
  assert.equal(at(0), 20);
  assert.equal(at(20000), 15);
  assert.equal(at(99999), 15);
  assert.equal(at(-5000), 20);
  assert.equal(at(10000, 'hard'), 23);
  assert.equal(scoreAnswer({ correct: false, difficulty: 'hard', elapsedMs: 0, limitMs: 1 }), 0);
});

test('streaks', () => {
  const base = { today: '2026-03-01', yesterday: '2026-02-28' };
  assert.deepEqual(nextStreak({ ...base, streak: 4, lastActiveDate: '2026-02-28' }), { streak: 5, isNewDay: true });
  assert.deepEqual(nextStreak({ ...base, streak: 4, lastActiveDate: '2026-03-01' }), { streak: 4, isNewDay: false });
  assert.deepEqual(nextStreak({ ...base, streak: 4, lastActiveDate: '2026-02-27' }), { streak: 1, isNewDay: true });
  assert.deepEqual(nextStreak({ ...base, streak: 0, lastActiveDate: null }), { streak: 1, isNewDay: true });
});

test('xp: perfect run, replay discount, streak cap and no reward for zero correct', () => {
  const run = { points: 100, correct: 5, total: 5, isReplay: false, dailyBonus: 0, streak: 1, isNewDay: false };
  assert.equal(computeXp(run).total, 100 + 10 + 10 + 25);
  assert.equal(computeXp({ ...run, isReplay: true }).total, 25 + 2 + 2 + 6);
  assert.equal(computeXp({ ...run, streak: 30, isNewDay: true }).parts.streak, 35);
  assert.equal(computeXp({ ...run, points: 0, correct: 0, dailyBonus: 50, isNewDay: true }).total, 0);
});

test('achievements unlock from real activity and only once', () => {
  const user = { level: 1, longestStreak: 1, badgeIds: [], stats: { quizzesCompleted: 1, correctAnswers: 10, perfectScores: 1 } };
  const ids = newAchievements(user, { science: { correct: 25 } }).map((a) => a.id);
  assert.deepEqual(ids.sort(), ['correct_10', 'first_quiz', 'perfect_score', 'science_expert']);
  assert.deepEqual(newAchievements({ ...user, badgeIds: ids }, {}), []);
  assert.equal(new Set(ACHIEVEMENTS.map((a) => a.id)).size, ACHIEVEMENTS.length);
});

test('room winners: ties are shared, solo and scoreless rooms have none', () => {
  assert.deepEqual(roomWinners({ a: { score: 5 }, b: { score: 9 } }), ['b']);
  assert.deepEqual(roomWinners({ a: { score: 9 }, b: { score: 9 } }), ['a', 'b']);
  assert.deepEqual(roomWinners({ a: { score: 9 } }), []);
  assert.deepEqual(roomWinners({ a: { score: 0 }, b: { score: 0 } }), []);
});

test('dates: ISO weeks across year boundaries', () => {
  const key = (s) => weekKey(Date.parse(s));
  assert.equal(key('2026-01-01T00:00:00Z'), '2026-W01');
  assert.equal(key('2027-01-03T23:59:59Z'), '2026-W53');
  assert.equal(key('2027-01-04T00:00:00Z'), '2027-W01');
  assert.equal(dayKey(Date.parse('2026-12-31T23:59:59Z')), '2026-12-31');
  assert.equal(monthKey(Date.parse('2026-12-31T23:59:59Z')), '2026-12');
});

test('shuffle keeps every item, and seeded order is repeatable', () => {
  const items = [1, 2, 3, 4, 5, 6, 7];
  assert.deepEqual(shuffle(items, seededRandom('x')), shuffle(items, seededRandom('x')));
  assert.deepEqual([...shuffle(items)].sort(), items);
  assert.deepEqual(items, [1, 2, 3, 4, 5, 6, 7]);
});

test('seed content is complete, consistent and does not reveal answers by option id', () => {
  const { quizzes, questions } = buildSeed(CATEGORIES, QUIZZES);
  assert.equal(CATEGORIES.length, 10);
  assert.equal(quizzes.length, 30);
  assert.equal(new Set(questions.map((q) => q.id)).size, questions.length);
  for (const q of questions) {
    assert.ok(q.options.some((o) => o.id === q.correctOptionId), q.id);
    assert.equal(new Set(q.options.map((o) => o.text)).size, q.options.length, q.id);
    assert.ok(q.explanation.length > 10, q.id);
  }
  const counts = {};
  for (const q of questions.filter((x) => x.type !== 'true_false')) counts[q.correctOptionId] = (counts[q.correctOptionId] ?? 0) + 1;
  const total = Object.values(counts).reduce((a, b) => a + b, 0);
  for (const id of 'abcd') assert.ok(counts[id] / total > 0.12 && counts[id] / total < 0.4, `${id}: ${counts[id]}/${total}`);
});

import { onDocumentWritten } from 'firebase-functions/v2/firestore';
import { onSchedule } from 'firebase-functions/v2/scheduler';
import { db, REGION } from './config.js';
import { dayKey, weekKey } from './dates.js';
import { broadcast, notifyUser } from './notify.js';
import { ensureDailyChallenge } from './quiz.js';

const DAY_MS = 86400000;

/** Keeps the counters shown on quiz cards equal to the real number of questions. */
export const syncQuestionCount = onDocumentWritten({ document: 'questions/{id}', region: REGION }, async (event) => {
  const before = event.data.before.data()?.quizId;
  const after = event.data.after.data()?.quizId;
  if (before === after) return;
  for (const quizId of new Set([before, after].filter(Boolean))) {
    const ref = db.doc(`quizzes/${quizId}`);
    const count = (await db.collection('questions').where('quizId', '==', quizId).count().get()).data().count;
    if ((await ref.get()).exists) await ref.update({ questionCount: count });
  }
});

export const dailyChallenge = onSchedule({ schedule: '5 0 * * *', timeZone: 'UTC', region: REGION }, async () => {
  await ensureDailyChallenge();
});

export const dailyReminder = onSchedule({ schedule: '0 9 * * *', timeZone: 'UTC', region: REGION }, async () => {
  await ensureDailyChallenge();
  await broadcast({ type: 'daily', title: "Today's challenge is ready", body: 'Ten subjects, one question each. Finish it for bonus XP.', route: '/home' });
});

/** Walks a query in pages so reminders scale past one batch. */
async function eachDoc(query, handler) {
  let cursor = null;
  for (;;) {
    const page = await (cursor ? query.startAfter(cursor) : query).limit(200).get();
    await Promise.all(page.docs.map(handler));
    if (page.size < 200) return;
    cursor = page.docs.at(-1);
  }
}

export const streakReminder = onSchedule({ schedule: '0 17 * * *', timeZone: 'UTC', region: REGION, timeoutSeconds: 540 }, async () => {
  const atRisk = db.collection('users').where('lastActiveDate', '==', dayKey(Date.now() - DAY_MS)).where('streak', '>=', 2).orderBy('streak');
  await eachDoc(atRisk, (d) => notifyUser(d.id, {
    type: 'streak', title: `Keep your ${d.data().streak}-day streak`, body: 'One quiz before midnight UTC keeps it alive.', route: '/home',
  }));
});

export const weeklySummary = onSchedule({ schedule: '0 8 * * 1', timeZone: 'UTC', region: REGION, timeoutSeconds: 540 }, async () => {
  const board = `leaderboard/week_${weekKey(Date.now() - DAY_MS)}/entries`;
  let rank = 0;
  await eachDoc(db.collection(board).orderBy('xp', 'desc'), (d) => {
    rank += 1;
    return notifyUser(d.id, { type: 'weekly', title: 'Your week on ZakIQ', body: `You earned ${d.data().xp} XP and finished #${rank}.`, route: '/leaderboard' });
  });
});

/** Removes abandoned sessions and old rooms. */
export const cleanup = onSchedule({ schedule: '30 3 * * *', timeZone: 'UTC', region: REGION, timeoutSeconds: 540 }, async () => {
  const writer = db.bulkWriter();
  for (const name of ['rooms', 'room_questions']) {
    await eachDoc(db.collection(name).where('expiresAt', '<', new Date()).orderBy('expiresAt'), (d) => { writer.delete(d.ref); });
  }
  // Two extra days keep finished daily and room runs from being repeatable.
  await eachDoc(db.collection('quiz_sessions').where('expiresAt', '<', new Date(Date.now() - 2 * DAY_MS)).orderBy('expiresAt'), (d) => { writer.delete(d.ref); });
  await writer.close();
});

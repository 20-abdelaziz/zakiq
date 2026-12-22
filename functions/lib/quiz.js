import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { FAST_AVG_MS, newAchievements } from './achievements.js';
import { callOptions, db } from './config.js';
import { dayKey, monthKey, weekKey } from './dates.js';
import { docId, isGuest, requireAuth } from './guard.js';
import { notifyUser } from './notify.js';
import { finishRoomIfDone } from './rooms.js';
import {
  computeXp, LATE_GRACE_MS, levelForXp, nextStreak, scoreAnswer, seededRandom, shuffle,
} from './scoring.js';

const DAY_MS = 86400000;
const DAILY_SECONDS = 20;
const DAILY_BONUS_XP = 50;
const RELAXED_FACTOR = 3;

/** Creates the day's challenge once: one question from every category that has any. */
export async function ensureDailyChallenge(now = Date.now()) {
  const date = dayKey(now);
  const ref = db.doc(`daily_challenges/${date}`);
  const existing = await ref.get();
  if (existing.exists) return existing.data();

  const random = seededRandom(date);
  const [quizzes, categories] = await Promise.all([
    db.collection('quizzes').where('published', '==', true).get(),
    db.collection('categories').orderBy('order').get(),
  ]);
  const live = new Set(quizzes.docs.map((d) => d.id));
  const picked = [];
  for (const category of categories.docs) {
    const pool = await db.collection('questions').where('categoryId', '==', category.id).select('quizId').get();
    const ids = pool.docs.filter((d) => live.has(d.get('quizId'))).map((d) => d.id).sort();
    if (ids.length > 0) picked.push(ids[Math.floor(random() * ids.length)]);
  }
  if (picked.length === 0) throw new HttpsError('failed-precondition', 'No published questions yet.');
  const challenge = {
    date, title: 'Daily Mix', questionIds: shuffle(picked, random), questionCount: picked.length,
    secondsPerQuestion: DAILY_SECONDS, bonusXp: DAILY_BONUS_XP, createdAt: FieldValue.serverTimestamp(),
  };
  // create() loses gracefully if another request made it first.
  await ref.create(challenge).catch((e) => { if (e.code !== 6) throw e; });
  return (await ref.get()).data();
}

export const getDailyChallenge = onCall(callOptions, async (request) => {
  requireAuth(request);
  const { date, title, questionCount, secondsPerQuestion, bonusXp } = await ensureDailyChallenge();
  return { date, title, questionCount, secondsPerQuestion, bonusXp };
});

export async function pickQuizQuestions(quizId) {
  const quiz = (await db.doc(`quizzes/${quizId}`).get()).data();
  if (!quiz || !quiz.published) throw new HttpsError('not-found', 'This quiz is not available.');
  const pool = await db.collection('questions').where('quizId', '==', quizId).select().get();
  if (pool.empty) throw new HttpsError('failed-precondition', 'This quiz has no questions yet.');
  const questionIds = shuffle(pool.docs.map((d) => d.id)).slice(0, quiz.questionsPerPlay);
  return { quiz, questionIds };
}

async function loadQuestions(ids) {
  const docs = await db.getAll(...ids.map((id) => db.doc(`questions/${id}`)));
  const found = docs.filter((d) => d.exists);
  if (found.length === 0) throw new HttpsError('failed-precondition', 'This quiz has no questions yet.');
  return found.map((d) => ({ id: d.id, ...d.data() }));
}

function buildSession({ uid, guest, mode, meta, questions, now }) {
  return {
    uid, guest, mode, ...meta, status: 'active',
    // `key` never leaves the server until a question has been answered.
    key: Object.fromEntries(questions.map((q) => [q.id, {
      correctOptionId: q.correctOptionId, explanation: q.explanation ?? '', categoryId: q.categoryId, difficulty: q.difficulty,
    }])),
    questions: questions.map((q) => ({
      id: q.id, type: q.type, text: q.text, imageUrl: q.imageUrl ?? null, categoryId: q.categoryId, difficulty: q.difficulty,
      options: q.type === 'true_false' ? q.options : shuffle(q.options),
    })),
    answers: {}, index: 0, clockStartedAt: now, clockIndex: 0,
    createdAt: FieldValue.serverTimestamp(), createdMs: now, expiresAt: Timestamp.fromMillis(now + DAY_MS),
  };
}

function publicSession(id, s, now) {
  // On resume, the question that was on screen keeps the clock it already had.
  const limitMs = s.secondsPerQuestion * 1000;
  const running = s.clockIndex === s.index;
  return {
    sessionId: id, mode: s.mode, quizId: s.quizId, title: s.title, categoryId: s.categoryId, difficulty: s.difficulty,
    secondsPerQuestion: s.secondsPerQuestion, roomCode: s.roomCode ?? null, questions: s.questions, index: s.index,
    remainingMs: running ? Math.max(0, limitMs - (now - s.clockStartedAt)) : limitMs,
    points: Object.values(s.answers).reduce((sum, a) => sum + a.points, 0),
    correct: Object.values(s.answers).filter((a) => a.isCorrect).length,
  };
}

/** Starts a quiz, today's challenge, or this player's run in a room. */
export const startQuiz = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const guest = isGuest(request);
  const { mode = 'quiz' } = request.data ?? {};
  const now = Date.now();

  let ref; let meta; let questionIds;
  if (mode === 'quiz') {
    const quizId = docId(request.data.quizId, 'quizId');
    const picked = await pickQuizQuestions(quizId);
    const { quiz } = picked;
    questionIds = picked.questionIds;
    // One live run per quiz: reopening resumes it, so answers cannot be previewed in a second run.
    ref = db.doc(`quiz_sessions/quiz_${quizId}_${uid}`);
    meta = {
      resultId: db.collection('results').doc().id, quizId, title: quiz.title, categoryId: quiz.categoryId,
      difficulty: quiz.difficulty, secondsPerQuestion: quiz.secondsPerQuestion,
    };
  } else if (mode === 'daily') {
    // Daily and room runs can be resumed but never repeated.
    const daily = await ensureDailyChallenge(now);
    ref = db.doc(`quiz_sessions/daily_${daily.date}_${uid}`);
    meta = { resultId: ref.id, quizId: `daily_${daily.date}`, title: daily.title, categoryId: null, difficulty: 'medium', secondsPerQuestion: daily.secondsPerQuestion, dailyBonus: daily.bonusXp };
    questionIds = daily.questionIds;
  } else if (mode === 'room') {
    const code = docId(request.data.roomCode, 'roomCode');
    const [room, secret] = await db.getAll(db.doc(`rooms/${code}`), db.doc(`room_questions/${code}`));
    if (!room.exists || !room.data().playerIds.includes(uid)) throw new HttpsError('not-found', 'Room not found.');
    if (room.data().status !== 'active') throw new HttpsError('failed-precondition', 'This room is not in play.');
    const r = room.data();
    ref = db.doc(`quiz_sessions/room_${code}_${uid}`);
    meta = { resultId: ref.id, quizId: r.quizId, title: r.quizTitle, categoryId: r.categoryId, difficulty: r.difficulty, secondsPerQuestion: r.secondsPerQuestion, roomCode: code };
    questionIds = secret.data().questionIds;
  } else {
    throw new HttpsError('invalid-argument', 'Unknown quiz mode.');
  }

  // Relaxed timing triples the clock and gives up the speed bonus. Rooms stay on equal terms.
  if (request.data?.relaxed === true && mode !== 'room') {
    meta.secondsPerQuestion *= RELAXED_FACTOR;
    meta.relaxed = true;
  }
  const questions = await loadQuestions(questionIds);
  const session = await db.runTransaction(async (tx) => {
    const existing = await tx.get(ref);
    const live = existing.exists && existing.data().status === 'active' && existing.data().expiresAt.toMillis() > now;
    if (live) return existing.data();
    if (existing.exists && mode !== 'quiz') {
      throw new HttpsError('failed-precondition', mode === 'daily' ? "You already finished today's challenge." : 'You already finished this room.');
    }
    const fresh = buildSession({ uid, guest, mode, meta, questions, now });
    tx.set(ref, fresh);
    return fresh;
  });
  return publicSession(ref.id, session, now);
});

function ownSession(snap, uid) {
  const session = snap.data();
  if (!session || session.uid !== uid) throw new HttpsError('not-found', 'Quiz session not found.');
  if (session.status !== 'active') throw new HttpsError('failed-precondition', 'This quiz is already finished.');
  return session;
}

/** Starts the server clock for the question now on screen. It can never be restarted. */
export const beginQuestion = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const ref = db.doc(`quiz_sessions/${docId(request.data?.sessionId, 'sessionId')}`);
  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const session = ownSession(await tx.get(ref), uid);
    if (session.clockIndex < session.index) tx.update(ref, { clockIndex: session.index, clockStartedAt: now });
  });
  return { ok: true };
});

/** Marks one answer. `optionId: null` means the time ran out. */
export const submitAnswer = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const now = Date.now();
  const ref = db.doc(`quiz_sessions/${docId(request.data?.sessionId, 'sessionId')}`);
  const questionId = docId(request.data?.questionId, 'questionId');
  const optionId = request.data?.optionId == null ? null : docId(request.data.optionId, 'optionId');

  return db.runTransaction(async (tx) => {
    const session = ownSession(await tx.get(ref), uid);
    const reply = (answer) => ({
      ...answer, correctOptionId: session.key[questionId].correctOptionId, explanation: session.key[questionId].explanation,
    });
    // A retry after a dropped connection gets the original verdict back.
    if (session.answers[questionId]) return reply(session.answers[questionId]);

    const question = session.questions[session.index];
    if (!question || question.id !== questionId) throw new HttpsError('failed-precondition', 'That is not the current question.');
    if (optionId !== null && !question.options.some((o) => o.id === optionId)) {
      throw new HttpsError('invalid-argument', 'Unknown answer option.');
    }
    const limitMs = session.secondsPerQuestion * 1000;
    const elapsedMs = Math.max(0, now - session.clockStartedAt);
    const timedOut = optionId === null || elapsedMs > limitMs + LATE_GRACE_MS;
    const isCorrect = !timedOut && optionId === session.key[questionId].correctOptionId;
    const answer = {
      optionId, isCorrect, timedOut, elapsedMs: Math.min(elapsedMs, limitMs),
      points: scoreAnswer({ correct: isCorrect, difficulty: question.difficulty, elapsedMs: session.relaxed ? limitMs : elapsedMs, limitMs }),
    };

    let roomRef = null;
    if (session.roomCode) {
      roomRef = db.doc(`rooms/${session.roomCode}`);
      const room = (await tx.get(roomRef)).data();
      if (room?.status !== 'active' || now > room.endsAt.toMillis()) throw new HttpsError('failed-precondition', 'This room has ended.');
    }
    // Falling back to `now` keeps the clock running if the client never calls beginQuestion.
    tx.update(ref, { [`answers.${questionId}`]: answer, index: session.index + 1, clockStartedAt: now });
    if (roomRef) {
      tx.update(roomRef, {
        [`players.${uid}.score`]: FieldValue.increment(answer.points),
        [`players.${uid}.correct`]: FieldValue.increment(isCorrect ? 1 : 0),
        [`players.${uid}.answered`]: FieldValue.increment(1),
      });
    }
    return reply(answer);
  });
});

export function addProgress(progress, session) {
  const categories = structuredClone(progress?.categories ?? {});
  for (const q of session.questions) {
    const a = session.answers[q.id];
    const c = categories[q.categoryId] ??= { answered: 0, correct: 0, timeMs: 0, easy: { answered: 0, correct: 0 }, medium: { answered: 0, correct: 0 }, hard: { answered: 0, correct: 0 } };
    const hit = a.isCorrect ? 1 : 0;
    c.answered += 1; c.correct += hit; c.timeMs += a.elapsedMs;
    const level = c[q.difficulty] ??= { answered: 0, correct: 0 };
    level.answered += 1; level.correct += hit;
  }
  return categories;
}

/** Writes the result and every reward in one transaction. Safe to retry. */
export const finishQuiz = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const sessionId = docId(request.data?.sessionId, 'sessionId');
  const now = Date.now();
  const today = dayKey(now);
  const refs = {
    session: db.doc(`quiz_sessions/${sessionId}`), user: db.doc(`users/${uid}`),
    progress: db.doc(`user_progress/${uid}`),
  };

  const outcome = await db.runTransaction(async (tx) => {
    const [sessionSnap, userSnap, progressSnap] = await tx.getAll(refs.session, refs.user, refs.progress);
    const resultId = sessionSnap.data()?.uid === uid ? sessionSnap.data().resultId : null;
    if (resultId && sessionSnap.data().status === 'finished') {
      return { resultId, result: (await tx.get(db.doc(`results/${resultId}`))).data(), unlocked: [] };
    }
    const session = ownSession(sessionSnap, uid);
    const user = userSnap.data();
    if (!user) throw new HttpsError('not-found', 'Profile not found.');
    if (session.index < session.questions.length) throw new HttpsError('failed-precondition', 'Answer every question first.');

    const answers = Object.values(session.answers);
    const total = session.questions.length;
    const correct = answers.filter((a) => a.isCorrect).length;
    const points = answers.reduce((s, a) => s + a.points, 0);
    const durationMs = answers.reduce((s, a) => s + a.elapsedMs, 0);
    const percent = Math.round((correct / total) * 100);

    const progress = progressSnap.data();
    const best = progress?.quizzes?.[session.quizId];
    const isDaily = session.mode === 'daily';
    const { streak, isNewDay } = nextStreak({
      streak: user.streak, lastActiveDate: user.lastActiveDate, today, yesterday: dayKey(now - DAY_MS),
    });
    const { total: gainedXp, parts } = computeXp({
      points, correct, total, streak, isNewDay, isReplay: !isDaily && Boolean(best), dailyBonus: isDaily ? session.dailyBonus : 0,
    });
    const xp = user.xp + gainedXp;
    const level = levelForXp(xp);
    const isFast = total >= 5 && percent >= 80 && durationMs / total < FAST_AVG_MS;
    const stats = {
      ...user.stats,
      quizzesCompleted: user.stats.quizzesCompleted + 1,
      correctAnswers: user.stats.correctAnswers + correct,
      questionsAnswered: user.stats.questionsAnswered + total,
      perfectScores: user.stats.perfectScores + (correct === total ? 1 : 0),
      fastQuizzes: user.stats.fastQuizzes + (isFast ? 1 : 0),
      dailyCompleted: user.stats.dailyCompleted + (isDaily ? 1 : 0),
    };
    const categories = addProgress(progress, session);
    const nextUser = { ...user, xp, level, streak, longestStreak: Math.max(user.longestStreak, streak), stats };
    const unlocked = newAchievements(nextUser, categories);

    const result = {
      uid, username: user.username, mode: session.mode, quizId: session.quizId, title: session.title,
      categoryId: session.categoryId, difficulty: session.difficulty, roomCode: session.roomCode ?? null,
      correct, total, percent, points, durationMs, xp: gainedXp, xpParts: parts, isReplay: Boolean(best),
      levelBefore: user.level, level, streak, createdAt: Timestamp.fromMillis(now),
      review: session.questions.map((q) => ({ ...q, ...session.answers[q.id], correctOptionId: session.key[q.id].correctOptionId, explanation: session.key[q.id].explanation })),
    };
    tx.create(db.doc(`results/${resultId}`), result);
    // The answer key is no longer needed once the result exists.
    tx.update(refs.session, { status: 'finished', key: FieldValue.delete(), questions: [] });
    tx.update(refs.user, {
      xp, level, streak, longestStreak: nextUser.longestStreak, lastActiveDate: today, stats,
      ...(isDaily ? { lastDailyDate: today } : {}),
      ...(unlocked.length ? { badgeIds: FieldValue.arrayUnion(...unlocked.map((a) => a.id)) } : {}),
    });
    tx.set(refs.progress, {
      uid, categories, updatedAt: FieldValue.serverTimestamp(),
      ...(isDaily ? {} : { quizzes: { [session.quizId]: { best: Math.max(best?.best ?? 0, percent), attempts: (best?.attempts ?? 0) + 1 } } }),
    }, { merge: true });
    for (const a of unlocked) {
      tx.set(db.doc(`badges/${uid}_${a.id}`), { uid, achievementId: a.id, unlockedAt: FieldValue.serverTimestamp() });
    }
    if (!user.isGuest && gainedXp > 0) {
      const identity = { uid, username: user.username, photoUrl: user.photoUrl, level, updatedAt: FieldValue.serverTimestamp() };
      const add = (board, value) => tx.set(db.doc(`leaderboard/${board}/entries/${uid}`), { ...identity, xp: value }, { merge: true });
      add('global', xp);
      add(`week_${weekKey(now)}`, FieldValue.increment(gainedXp));
      add(`month_${monthKey(now)}`, FieldValue.increment(gainedXp));
      if (session.categoryId) add(`category_${session.categoryId}`, FieldValue.increment(gainedXp));
    }
    return { resultId, result, unlocked, roomCode: session.roomCode };
  });

  for (const a of outcome.unlocked) {
    await notifyUser(uid, { type: 'achievement', title: 'Achievement unlocked', body: `${a.title}: ${a.description}`, route: '/achievements' });
  }
  if (outcome.roomCode) await finishRoomIfDone(outcome.roomCode, uid);
  const { createdAt, ...result } = outcome.result;
  return {
    resultId: outcome.resultId, ...result, createdAtMs: createdAt.toMillis(),
    unlocked: outcome.unlocked.map(({ id, title, description, icon }) => ({ id, title, description, icon })),
  };
});

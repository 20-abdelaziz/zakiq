/** Plays the real functions through the client SDK. Needs all emulators plus `npm run seed -- --emulator`. */
import assert from 'node:assert/strict';
import { after, before, test } from 'node:test';
import { initializeApp as adminApp } from 'firebase-admin/app';
import { getAuth as adminAuth } from 'firebase-admin/auth';
import { getFirestore as adminDb } from 'firebase-admin/firestore';
import { deleteApp, initializeApp } from 'firebase/app';
import { connectAuthEmulator, createUserWithEmailAndPassword, getAuth, signInAnonymously } from 'firebase/auth';
import { connectFunctionsEmulator, getFunctions, httpsCallable } from 'firebase/functions';

process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:9099';
adminApp({ projectId: 'demo-zakiq' });
const db = adminDb();
const run = Math.random().toString(36).slice(2, 10);
const apps = [];

async function player(name, { guest = false } = {}) {
  const app = initializeApp({ projectId: 'demo-zakiq', apiKey: 'demo' }, `${name}${run}`);
  apps.push(app);
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  const functions = getFunctions(app, 'europe-west1');
  connectFunctionsEmulator(functions, '127.0.0.1', 5001);
  const { user } = guest ? await signInAnonymously(auth) : await createUserWithEmailAndPassword(auth, `${name}${run}@example.com`, 'Passw0rd!');
  const call = async (fn, data) => (await httpsCallable(functions, fn)(data)).data;
  await call('ensureProfile', guest ? {} : { username: `${name}${run}` });
  return { uid: user.uid, call, profile: async () => (await db.doc(`users/${user.uid}`).get()).data() };
}

const answerKey = async (id) => (await db.doc(`questions/${id}`).get()).data().correctOptionId;

async function play(p, start, { wrong = 0 } = {}) {
  const s = await p.call('startQuiz', start);
  for (const [i, q] of s.questions.entries()) {
    if (i > 0) await p.call('beginQuestion', { sessionId: s.sessionId });
    const key = await answerKey(q.id);
    const optionId = i < wrong ? q.options.find((o) => o.id !== key).id : key;
    const r = await p.call('submitAnswer', { sessionId: s.sessionId, questionId: q.id, optionId });
    assert.equal(r.isCorrect, i >= wrong);
    assert.equal(r.correctOptionId, key);
  }
  return { session: s, result: await p.call('finishQuiz', { sessionId: s.sessionId }) };
}

const rejects = (promise, code) => assert.rejects(promise, (e) => e.code === `functions/${code}` || assert.fail(`${e.code}: ${e.message}`));

let ann; let ben;
before(async () => { [ann, ben] = await Promise.all([player('ann'), player('ben')]); });
after(() => Promise.all(apps.map(deleteApp)));

test('a full quiz: no answers leak, rewards add up, badges unlock, leaderboard updates', async () => {
  const { session, result } = await play(ann, { mode: 'quiz', quizId: 'science_easy' });
  assert.ok(!JSON.stringify(session).includes('correctOptionId'));
  assert.ok(!JSON.stringify(session).includes('explanation'));
  assert.equal(result.correct, 6);
  assert.equal(result.percent, 100);
  assert.equal(result.xp, Object.values(result.xpParts).reduce((a, b) => a + b, 0));
  assert.deepEqual(result.unlocked.map((a) => a.id).sort(), ['first_quiz', 'perfect_score', 'speed_champion']);
  const me = await ann.profile();
  assert.equal(me.xp, result.xp);
  assert.equal(me.streak, 1);
  assert.equal((await db.doc(`leaderboard/global/entries/${ann.uid}`).get()).data().xp, me.xp);
  assert.equal((await db.doc(`leaderboard/category_science/entries/${ann.uid}`).get()).data().xp, me.xp);
  assert.equal((await db.doc(`badges/${ann.uid}_perfect_score`).get()).exists, true);
  assert.equal((await db.doc(`user_progress/${ann.uid}`).get()).data().categories.science.correct, 6);

  const again = await ann.call('finishQuiz', { sessionId: session.sessionId });
  assert.equal(again.resultId, result.resultId);
  assert.equal((await ann.profile()).xp, me.xp, 'finishing twice pays once');

  const replay = await play(ann, { mode: 'quiz', quizId: 'science_easy' });
  assert.equal(replay.result.isReplay, true);
  assert.ok(replay.result.xp < result.xp / 2);
});

test('cheating attempts are refused', async () => {
  const s = await ben.call('startQuiz', { mode: 'quiz', quizId: 'history_easy' });
  await rejects(ben.call('finishQuiz', { sessionId: s.sessionId }), 'failed-precondition');
  await rejects(ben.call('submitAnswer', { sessionId: s.sessionId, questionId: s.questions[2].id, optionId: 'a' }), 'failed-precondition');
  await rejects(ann.call('submitAnswer', { sessionId: s.sessionId, questionId: s.questions[0].id, optionId: 'a' }), 'not-found');
  const resumed = await ben.call('startQuiz', { mode: 'quiz', quizId: 'history_easy' });
  assert.deepEqual(resumed.questions, s.questions, 'a second start resumes the same run');

  // Changing an answer after seeing the verdict returns the first verdict.
  const q = s.questions[0]; const key = await answerKey(q.id);
  const bad = q.options.find((o) => o.id !== key).id;
  await ben.call('submitAnswer', { sessionId: s.sessionId, questionId: q.id, optionId: bad });
  assert.equal((await ben.call('submitAnswer', { sessionId: s.sessionId, questionId: q.id, optionId: key })).isCorrect, false);

  // A late correct answer counts as timed out, whatever the client says.
  await db.doc(`quiz_sessions/${s.sessionId}`).update({ clockStartedAt: Date.now() - 60000, clockIndex: 1 });
  const late = await ben.call('submitAnswer', { sessionId: s.sessionId, questionId: s.questions[1].id, optionId: await answerKey(s.questions[1].id) });
  assert.equal(late.timedOut, true);
  assert.equal(late.points, 0);
  await rejects(ben.call('setAdminRole', { email: 'x@example.com', admin: true }), 'permission-denied');
  await rejects(ben.call('sendAnnouncement', { title: 'Hello', body: 'World' }), 'permission-denied');
});

test('the daily challenge pays its bonus and runs once', async () => {
  const daily = await ann.call('getDailyChallenge', {});
  assert.equal(daily.questionCount, 10);
  const { result } = await play(ann, { mode: 'daily' }, { wrong: 2 });
  assert.equal(result.xpParts.daily, 50);
  assert.equal(result.percent, 80);
  await rejects(ann.call('startQuiz', { mode: 'daily' }), 'failed-precondition');
});

test('a room: invite, join, same questions, live scores and one winner', async () => {
  const { code } = await ann.call('createRoom', { quizId: 'geography_easy' });
  await rejects(ann.call('startRoom', { code }), 'failed-precondition');
  await ann.call('inviteToRoom', { code, username: `BEN${run}` });
  const invites = await db.collection('notifications').where('uid', '==', ben.uid).where('type', '==', 'room').get();
  assert.equal(invites.size, 1);
  await ben.call('joinRoom', { code: code.toLowerCase() });
  await rejects(ben.call('startRoom', { code }), 'permission-denied');
  await ann.call('startRoom', { code });
  const [a, b] = await Promise.all([play(ann, { mode: 'room', roomCode: code }), play(ben, { mode: 'room', roomCode: code }, { wrong: 3 })]);
  assert.deepEqual(a.session.questions.map((q) => q.id), b.session.questions.map((q) => q.id));
  const room = (await db.doc(`rooms/${code}`).get()).data();
  assert.equal(room.status, 'finished');
  assert.deepEqual(room.winnerIds, [ann.uid]);
  assert.equal(room.players[ben.uid].correct, 3);
  assert.equal(room.players[ann.uid].score, a.result.points);
  assert.equal((await ann.profile()).stats.roomsWon, 1);
  await rejects(ben.call('startQuiz', { mode: 'room', roomCode: code }), 'failed-precondition');
});

test('a room settles after its deadline when someone disappears', async () => {
  const { code } = await ann.call('createRoom', { quizId: 'sports_easy' });
  await ben.call('joinRoom', { code });
  await ann.call('startRoom', { code });
  await play(ann, { mode: 'room', roomCode: code });
  assert.deepEqual(await ann.call('closeRoom', { code }), { closed: false });
  await db.doc(`rooms/${code}`).update({ endsAt: new Date(Date.now() - 1000) });
  assert.deepEqual(await ann.call('closeRoom', { code }), { closed: true });
  assert.deepEqual((await db.doc(`rooms/${code}`).get()).data().winnerIds, [ann.uid]);
});

test('profiles: unique usernames, public name sync, voice access', async () => {
  await play(ann, { mode: 'quiz', quizId: 'mathematics_easy' });
  await rejects(ben.call('updateProfile', { username: `ANN${run}` }), 'already-exists');
  await rejects(ben.call('updateProfile', { photoUrl: 'https://evil.example/x.png' }), 'invalid-argument');
  await ann.call('updateProfile', { username: `zed${run}`, bio: 'Hi' });
  assert.equal((await db.doc(`leaderboard/global/entries/${ann.uid}`).get()).data().username, `zed${run}`);
  assert.equal((await db.doc(`usernames/ann${run}`).get()).exists, false);
  await ann.call('setVoiceAccess', { enabled: true, method: 'camera' });
  assert.equal((await ann.profile()).voiceAccess.method, 'camera');
  await ann.call('setVoiceAccess', { enabled: false });
  assert.equal((await ann.profile()).voiceAccess, null);
});

test('guests can play but not rank or enter rooms', async () => {
  const guest = await player('guest', { guest: true });
  const { result } = await play(guest, { mode: 'quiz', quizId: 'english_easy' });
  assert.ok(result.xp > 0);
  assert.equal((await db.doc(`leaderboard/global/entries/${guest.uid}`).get()).exists, false);
  await rejects(guest.call('createRoom', { quizId: 'english_easy' }), 'permission-denied');
});

test('admins can promote verified users only', async () => {
  const boss = await player('boss');
  await adminAuth().setCustomUserClaims(boss.uid, { admin: true });
  await getAuth(apps.at(-1)).currentUser.getIdToken(true);
  await rejects(boss.call('setAdminRole', { email: `ben${run}@example.com`, admin: true }), 'failed-precondition');
  await adminAuth().updateUser(ben.uid, { emailVerified: true });
  await boss.call('setAdminRole', { email: `ben${run}@example.com`, admin: true });
  assert.equal((await adminAuth().getUser(ben.uid)).customClaims.admin, true);
  await rejects(boss.call('setAdminRole', { email: `boss${run}@example.com`, admin: false }), 'failed-precondition');
});

test('the AI coach reports clearly when no key is configured', async () => {
  await rejects(ben.call('aiAssistant', { messages: [{ role: 'user', text: 'Hi' }] }), 'failed-precondition');
});

test('deleting an account removes its data', async () => {
  const gone = await player('gone');
  await play(gone, { mode: 'quiz', quizId: 'general_easy' });
  await gone.call('deleteAccount', {});
  for (const path of [`users/${gone.uid}`, `user_progress/${gone.uid}`, `leaderboard/global/entries/${gone.uid}`, `usernames/gone${run}`]) {
    assert.equal((await db.doc(path).get()).exists, false, path);
  }
  assert.equal((await db.collection('results').where('uid', '==', gone.uid).get()).size, 0);
});

test('relaxed timing gives three times longer and no speed bonus', async () => {
  const normal = await play(ann, { mode: 'quiz', quizId: 'literature_easy' });
  const relaxed = await play(ben, { mode: 'quiz', quizId: 'literature_easy', relaxed: true });
  assert.equal(relaxed.session.secondsPerQuestion, normal.session.secondsPerQuestion * 3);
  assert.equal(relaxed.result.percent, 100);
  assert.ok(relaxed.result.points < normal.result.points);
});

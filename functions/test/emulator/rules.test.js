/** Needs the Firestore and Storage emulators. Run with: npm run test:rules */
import { readFileSync } from 'node:fs';
import { after, before, test } from 'node:test';
import { assertFails, assertSucceeds, initializeTestEnvironment } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where } from 'firebase/firestore';
import { getBytes, ref, uploadBytes } from 'firebase/storage';

const root = new URL('../../../', import.meta.url);
let env; let me; let other; let admin; let anon;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-zakiq-rules',
    firestore: { host: '127.0.0.1', port: 8080, rules: readFileSync(new URL('firestore.rules', root), 'utf8') },
    storage: { host: '127.0.0.1', port: 9199, rules: readFileSync(new URL('storage.rules', root), 'utf8') },
  });
  me = env.authenticatedContext('me');
  other = env.authenticatedContext('other');
  admin = env.authenticatedContext('boss', { admin: true });
  anon = env.unauthenticatedContext();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/me'), { username: 'me', xp: 10, notificationPrefs: { daily: true } });
    await setDoc(doc(db, 'questions/q1'), { text: 'Q', correctOptionId: 'a' });
    await setDoc(doc(db, 'quizzes/live'), { published: true });
    await setDoc(doc(db, 'quizzes/draft'), { published: false });
    await setDoc(doc(db, 'results/r1'), { uid: 'me', points: 1 });
    await setDoc(doc(db, 'quiz_sessions/s1'), { uid: 'me', key: {} });
    await setDoc(doc(db, 'rooms/ABC234'), { playerIds: ['me'] });
    await setDoc(doc(db, 'notifications/n1'), { uid: 'me' });
    await setDoc(doc(db, 'notifications/all'), { uid: 'all' });
    await setDoc(doc(db, 'leaderboard/global/entries/me'), { xp: 10 });
  });
});
after(() => env.cleanup());

const at = (ctx, path) => doc(ctx.firestore(), path);

test('scores, xp, badges and ranks cannot be written by players', async () => {
  await assertFails(updateDoc(at(me, 'users/me'), { xp: 99999 }));
  await assertFails(updateDoc(at(me, 'users/me'), { notificationPrefs: { daily: false }, xp: 1 }));
  await assertFails(setDoc(at(me, 'results/fake'), { uid: 'me', points: 999 }));
  await assertFails(updateDoc(at(me, 'results/r1'), { points: 999 }));
  await assertFails(setDoc(at(me, 'leaderboard/global/entries/me'), { xp: 999 }));
  await assertFails(setDoc(at(me, 'badges/me_x'), { uid: 'me' }));
  await assertFails(setDoc(at(me, 'user_progress/me'), {}));
  await assertFails(updateDoc(at(me, 'rooms/ABC234'), { winnerIds: ['me'] }));
});

test('answers and sessions are never readable by players', async () => {
  await assertFails(getDoc(at(me, 'questions/q1')));
  await assertFails(getDocs(collection(me.firestore(), 'questions')));
  await assertFails(getDoc(at(me, 'quiz_sessions/s1')));
  await assertFails(getDoc(at(me, 'room_questions/ABC234')));
  await assertSucceeds(getDoc(at(admin, 'questions/q1')));
});

test('personal data is private to its owner', async () => {
  await assertSucceeds(getDoc(at(me, 'users/me')));
  await assertFails(getDoc(at(other, 'users/me')));
  await assertFails(getDoc(at(other, 'results/r1')));
  await assertFails(getDoc(at(other, 'rooms/ABC234')));
  await assertFails(getDoc(at(anon, 'quizzes/live')));
  await assertSucceeds(getDoc(at(admin, 'users/me')));
});

test('preferences are editable and validated', async () => {
  await assertSucceeds(updateDoc(at(me, 'users/me'), { notificationPrefs: { daily: false, streak: true } }));
  await assertFails(updateDoc(at(me, 'users/me'), { notificationPrefs: { daily: 'no' } }));
  await assertFails(updateDoc(at(me, 'users/me'), { notificationPrefs: { admin: true } }));
  await assertSucceeds(updateDoc(at(me, 'users/me'), { notificationsSeenAt: serverTimestamp() }));
  await assertSucceeds(setDoc(at(me, 'users/me/tokens/t'), { platform: 'android', updatedAt: serverTimestamp() }));
  await assertFails(setDoc(at(other, 'users/me/tokens/t2'), { platform: 'android', updatedAt: serverTimestamp() }));
});

test('drafts are hidden and content is admin only', async () => {
  await assertFails(getDoc(at(me, 'quizzes/draft')));
  await assertFails(getDocs(collection(me.firestore(), 'quizzes')));
  await assertSucceeds(getDocs(query(collection(me.firestore(), 'quizzes'), where('published', '==', true))));
  const quiz = { title: 'New quiz', description: '', categoryId: 'science', difficulty: 'easy', secondsPerQuestion: 20, questionsPerPlay: 5, published: true };
  await assertFails(setDoc(at(me, 'quizzes/x'), quiz));
  await assertSucceeds(setDoc(at(admin, 'quizzes/x'), quiz));
  await assertFails(setDoc(at(admin, 'quizzes/y'), { ...quiz, secondsPerQuestion: 0 }));
  await assertFails(setDoc(at(admin, 'quizzes/y'), { ...quiz, difficulty: 'impossible' }));
  const question = { quizId: 'x', categoryId: 'science', type: 'true_false', text: 'Is it?', options: [{ id: 'true' }, { id: 'false' }], correctOptionId: 'true', explanation: '' };
  await assertSucceeds(setDoc(at(admin, 'questions/x1'), question));
  await assertFails(setDoc(at(admin, 'questions/x2'), { ...question, options: [] }));
  await assertFails(setDoc(at(admin, 'questions/x2'), { ...question, type: 'image' }));
});

test('notifications and reports', async () => {
  await assertSucceeds(getDocs(query(collection(me.firestore(), 'notifications'), where('uid', 'in', ['me', 'all']))));
  await assertFails(getDoc(at(other, 'notifications/n1')));
  await assertFails(deleteDoc(at(me, 'notifications/all')));
  await assertSucceeds(deleteDoc(at(me, 'notifications/n1')));
  const report = { uid: 'me', questionId: 'q1', quizId: 'live', questionText: 'Q', reason: 'Wrong answer', status: 'open', createdAt: serverTimestamp() };
  await assertSucceeds(setDoc(at(me, 'reports/a'), report));
  await assertFails(setDoc(at(me, 'reports/b'), { ...report, uid: 'other' }));
  await assertFails(getDoc(at(me, 'reports/a')));
  await assertSucceeds(updateDoc(at(admin, 'reports/a'), { status: 'resolved' }));
});

test('uploads: own avatar only, images only, admin question images', async () => {
  const png = new Uint8Array([137, 80, 78, 71]);
  const image = { contentType: 'image/png' };
  await assertSucceeds(uploadBytes(ref(me.storage(), 'avatars/me/avatar'), png, image));
  await assertSucceeds(getBytes(ref(other.storage(), 'avatars/me/avatar')));
  await assertFails(uploadBytes(ref(other.storage(), 'avatars/me/avatar'), png, image));
  await assertFails(uploadBytes(ref(me.storage(), 'avatars/me/avatar'), png, { contentType: 'text/html' }));
  await assertFails(uploadBytes(ref(me.storage(), 'avatars/me/avatar'), new Uint8Array(5 * 1024 * 1024 + 1), image));
  await assertFails(uploadBytes(ref(me.storage(), 'question_images/x.png'), png, image));
  await assertSucceeds(uploadBytes(ref(admin.storage(), 'question_images/x.png'), png, image));
});

import { getAuth } from 'firebase-admin/auth';
import { FieldValue } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { callOptions, db } from './config.js';
import { monthKey, weekKey } from './dates.js';
import { isGuest, requireAuth, text, username } from './guard.js';

const PREFS = { daily: true, streak: true, newQuizzes: true, achievements: true, events: true, weekly: true };

function newUser({ name, email, photoUrl, guest }) {
  return {
    username: name, fullName: '', bio: '', email: email ?? null, photoUrl: photoUrl ?? null, isGuest: guest,
    xp: 0, level: 1, streak: 0, longestStreak: 0, lastActiveDate: null,
    stats: { quizzesCompleted: 0, correctAnswers: 0, questionsAnswered: 0, perfectScores: 0, fastQuizzes: 0, dailyCompleted: 0, roomsWon: 0 },
    badgeIds: [], notificationPrefs: PREFS, voiceAccess: null, createdAt: FieldValue.serverTimestamp(),
  };
}

async function claimUsername(tx, uid, wanted, { strict }) {
  const candidates = strict ? [wanted] : [wanted, `${wanted.slice(0, 14)}_${uid.slice(0, 5)}`, `player_${uid.slice(0, 12)}`];
  for (const name of candidates) {
    const ref = db.doc(`usernames/${name.toLowerCase()}`);
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().uid === uid) return { name, ref };
  }
  throw new HttpsError('already-exists', 'That username is taken.');
}

/** Creates the profile on first sign-in, and upgrades it when a guest registers. */
export const ensureProfile = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const guest = isGuest(request);
  const token = request.auth.token;
  const requested = request.data?.username;
  // Never derived from the email address: usernames are public.
  const fallback = (token.name ?? '').replace(/[^\p{L}\p{N}_]/gu, '').slice(0, 20);
  const wanted = requested ? username(requested) : fallback.length >= 3 ? fallback : `player_${uid.slice(0, 6)}`;
  const userRef = db.doc(`users/${uid}`);

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    const user = snap.data();
    if (user && user.isGuest === guest) return { created: false };

    const { name, ref } = await claimUsername(tx, uid, wanted, { strict: false });
    if (user) {
      const old = user.username.toLowerCase();
      if (old !== name.toLowerCase()) tx.delete(db.doc(`usernames/${old}`));
      tx.update(userRef, { isGuest: false, username: name, email: token.email ?? null });
      if (user.xp > 0) {
        tx.set(db.doc(`leaderboard/global/entries/${uid}`), {
          uid, username: name, photoUrl: user.photoUrl, level: user.level, xp: user.xp, updatedAt: FieldValue.serverTimestamp(),
        });
      }
    } else {
      tx.set(userRef, newUser({ name, email: token.email, photoUrl: token.picture, guest }));
    }
    tx.set(ref, { uid });
    return { created: !user };
  });
});

/** Accepts only this user's own avatar object, so profiles cannot point at arbitrary URLs. */
export function isOwnAvatarUrl(url, uid) {
  try {
    const parsed = new URL(url);
    const hostOk = parsed.hostname === 'firebasestorage.googleapis.com'
      || (process.env.FUNCTIONS_EMULATOR === 'true' && ['localhost', '127.0.0.1', '10.0.2.2'].includes(parsed.hostname));
    return hostOk && parsed.pathname.endsWith(`/o/avatars%2F${uid}%2Favatar`);
  } catch {
    return false;
  }
}

export const updateProfile = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const data = request.data ?? {};
  const changes = {};
  if (data.fullName !== undefined) changes.fullName = text(data.fullName, 'Name', { max: 60 });
  if (data.bio !== undefined) changes.bio = text(data.bio, 'Bio', { max: 160 });
  if (data.photoUrl !== undefined) {
    if (data.photoUrl !== null && !isOwnAvatarUrl(data.photoUrl, uid)) {
      throw new HttpsError('invalid-argument', 'That image cannot be used.');
    }
    changes.photoUrl = data.photoUrl;
  }
  const wanted = data.username === undefined ? null : username(data.username);

  const now = Date.now();
  await db.runTransaction(async (tx) => {
    const userRef = db.doc(`users/${uid}`);
    const user = (await tx.get(userRef)).data();
    if (!user) throw new HttpsError('not-found', 'Profile not found.');
    let claim = null;
    if (wanted && wanted !== user.username) claim = await claimUsername(tx, uid, wanted, { strict: true });

    const publicChange = claim !== null || changes.photoUrl !== undefined;
    let entries = [];
    if (publicChange) {
      const progress = (await tx.get(db.doc(`user_progress/${uid}`))).data();
      const boards = ['global', `week_${weekKey(now)}`, `month_${monthKey(now)}`,
        ...Object.keys(progress?.categories ?? {}).map((c) => `category_${c}`)];
      entries = (await tx.getAll(...boards.map((b) => db.doc(`leaderboard/${b}/entries/${uid}`)))).filter((e) => e.exists);
    }

    if (claim) {
      changes.username = claim.name;
      if (user.username.toLowerCase() !== claim.name.toLowerCase()) {
        tx.delete(db.doc(`usernames/${user.username.toLowerCase()}`));
      }
      tx.set(claim.ref, { uid });
    }
    if (Object.keys(changes).length > 0) tx.update(userRef, changes);
    for (const entry of entries) {
      tx.update(entry.ref, {
        username: changes.username ?? user.username,
        photoUrl: changes.photoUrl === undefined ? user.photoUrl : changes.photoUrl,
      });
    }
  });
  return { ok: true };
});

/**
 * Records that the voice assistant step was completed. The photo itself never
 * leaves the device; this is an activation record, not an identity or age check.
 */
export const setVoiceAccess = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  const { enabled, method } = request.data ?? {};
  if (typeof enabled !== 'boolean' || (enabled && !['camera', 'accessible'].includes(method))) {
    throw new HttpsError('invalid-argument', 'Invalid voice access request.');
  }
  await db.doc(`users/${uid}`).update({
    voiceAccess: enabled ? { method, verifiedAt: FieldValue.serverTimestamp() } : null,
  });
  return { ok: true };
});

/** Permanently removes the account and all personal data. */
export const deleteAccount = onCall(callOptions, async (request) => {
  const uid = requireAuth(request);
  if (Date.now() / 1000 - request.auth.token.auth_time > 600) {
    throw new HttpsError('failed-precondition', 'Please sign in again before deleting your account.');
  }
  const user = (await db.doc(`users/${uid}`).get()).data();
  const writer = db.bulkWriter();
  for (const collection of ['results', 'badges', 'notifications', 'quiz_sessions', 'reports', 'ai_usage']) {
    const docs = await db.collection(collection).where('uid', '==', uid).select().get();
    docs.forEach((d) => writer.delete(d.ref));
  }
  const boards = await db.collection('leaderboard').listDocuments();
  boards.forEach((b) => writer.delete(b.collection('entries').doc(uid)));
  if (user) writer.delete(db.doc(`usernames/${user.username.toLowerCase()}`));
  writer.delete(db.doc(`user_progress/${uid}`));
  await writer.close();
  await db.recursiveDelete(db.doc(`users/${uid}`));
  await getStorage().bucket().file(`avatars/${uid}/avatar`).delete({ ignoreNotFound: true });
  await getAuth().deleteUser(uid);
  return { ok: true };
});

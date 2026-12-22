import { randomInt } from 'node:crypto';
import { FieldValue, Timestamp } from 'firebase-admin/firestore';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { newAchievements } from './achievements.js';
import { callOptions, db } from './config.js';
import { docId, requireMember, username } from './guard.js';
import { notifyUser } from './notify.js';
import { pickQuizQuestions } from './quiz.js';
import { roomWinners } from './scoring.js';

const MAX_PLAYERS = 8;
/** No 0/O or 1/I, so codes are easy to read aloud. */
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const FEEDBACK_ALLOWANCE_S = 20;

const newCode = () => Array.from({ length: 6 }, () => ALPHABET[randomInt(ALPHABET.length)]).join('');

function seat(user) {
  return { username: user.username, photoUrl: user.photoUrl, score: 0, correct: 0, answered: 0, finished: false };
}

async function member(uid) {
  const user = (await db.doc(`users/${uid}`).get()).data();
  if (!user) throw new HttpsError('not-found', 'Profile not found.');
  return user;
}

export const createRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const quizId = docId(request.data?.quizId, 'quizId');
  const [user, { quiz, questionIds }] = await Promise.all([member(uid), pickQuizQuestions(quizId)]);
  for (let attempt = 0; attempt < 5; attempt += 1) {
    const code = newCode();
    const batch = db.batch();
    batch.create(db.doc(`rooms/${code}`), {
      code, hostId: uid, quizId, quizTitle: quiz.title, categoryId: quiz.categoryId, difficulty: quiz.difficulty,
      secondsPerQuestion: quiz.secondsPerQuestion, total: questionIds.length, status: 'waiting',
      playerIds: [uid], players: { [uid]: seat(user) }, winnerIds: [], createdAt: FieldValue.serverTimestamp(),
      expiresAt: Timestamp.fromMillis(Date.now() + 86400000),
    });
    batch.create(db.doc(`room_questions/${code}`), { questionIds, expiresAt: Timestamp.fromMillis(Date.now() + 86400000) });
    try {
      await batch.commit();
      return { code };
    } catch (error) {
      if (error.code !== 6) throw error; // 6 = code already in use, try another.
    }
  }
  throw new HttpsError('unavailable', 'Could not create a room. Please try again.');
});

export const joinRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const code = docId(request.data?.code, 'Room code').toUpperCase();
  const user = await member(uid);
  const ref = db.doc(`rooms/${code}`);
  await db.runTransaction(async (tx) => {
    const room = (await tx.get(ref)).data();
    if (!room) throw new HttpsError('not-found', 'No room has that code.');
    if (room.playerIds.includes(uid)) return;
    if (room.status !== 'waiting') throw new HttpsError('failed-precondition', 'That game has already started.');
    if (room.playerIds.length >= MAX_PLAYERS) throw new HttpsError('resource-exhausted', 'That room is full.');
    tx.update(ref, { playerIds: FieldValue.arrayUnion(uid), [`players.${uid}`]: seat(user) });
  });
  return { code };
});

export const startRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const ref = db.doc(`rooms/${docId(request.data?.code, 'Room code')}`);
  await db.runTransaction(async (tx) => {
    const room = (await tx.get(ref)).data();
    if (!room || room.hostId !== uid) throw new HttpsError('permission-denied', 'Only the host can start the game.');
    if (room.status !== 'waiting') return;
    if (room.playerIds.length < 2) throw new HttpsError('failed-precondition', 'Wait for at least one more player.');
    const lengthMs = room.total * (room.secondsPerQuestion + FEEDBACK_ALLOWANCE_S) * 1000;
    tx.update(ref, { status: 'active', startedAt: FieldValue.serverTimestamp(), endsAt: Timestamp.fromMillis(Date.now() + lengthMs) });
  });
  return { ok: true };
});

export const leaveRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const code = docId(request.data?.code, 'Room code');
  const ref = db.doc(`rooms/${code}`);
  const active = await db.runTransaction(async (tx) => {
    const room = (await tx.get(ref)).data();
    if (!room || !room.playerIds.includes(uid) || room.status === 'finished') return false;
    if (room.status === 'active') {
      // Keep the seat so scores stay comparable; the rest no longer wait for it.
      tx.update(ref, { [`players.${uid}.finished`]: true });
      return true;
    }
    const others = room.playerIds.filter((id) => id !== uid);
    if (others.length === 0) {
      tx.delete(ref);
      tx.delete(db.doc(`room_questions/${code}`));
    } else {
      tx.update(ref, {
        playerIds: others, [`players.${uid}`]: FieldValue.delete(), hostId: room.hostId === uid ? others[0] : room.hostId,
      });
    }
    return false;
  });
  if (active) await finishRoomIfDone(code);
  return { ok: true };
});

export const inviteToRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const code = docId(request.data?.code, 'Room code');
  const name = username(request.data?.username);
  const [room, target, me] = await Promise.all([
    db.doc(`rooms/${code}`).get(), db.doc(`usernames/${name.toLowerCase()}`).get(), member(uid),
  ]);
  if (!room.exists || !room.data().playerIds.includes(uid)) throw new HttpsError('not-found', 'Room not found.');
  if (room.data().status !== 'waiting') throw new HttpsError('failed-precondition', 'That game has already started.');
  if (!target.exists || target.data().uid === uid) throw new HttpsError('not-found', 'No other player has that username.');
  const invited = room.data().invitedIds ?? [];
  if (invited.includes(target.data().uid)) return { ok: true };
  if (invited.length >= 20) throw new HttpsError('resource-exhausted', 'Too many invitations for this room.');
  await room.ref.update({ invitedIds: FieldValue.arrayUnion(target.data().uid) });
  await notifyUser(target.data().uid, {
    type: 'room', title: `${me.username} challenged you`, body: `${room.data().quizTitle} - join with code ${code}`, route: `/rooms/${code}`,
  });
  return { ok: true };
});

/** Lets any participant settle a room once its time is up, even if someone vanished. */
export const closeRoom = onCall(callOptions, async (request) => {
  const uid = requireMember(request);
  const code = docId(request.data?.code, 'Room code');
  const room = (await db.doc(`rooms/${code}`).get()).data();
  if (!room || !room.playerIds.includes(uid)) throw new HttpsError('not-found', 'Room not found.');
  if (room.status !== 'active' || Date.now() < room.endsAt.toMillis()) return { closed: false };
  await finishRoomIfDone(code);
  return { closed: true };
});

/** Marks `uid` done, then declares winners once everyone is done or time is up. */
export async function finishRoomIfDone(code, uid = null) {
  const ref = db.doc(`rooms/${code}`);
  const winners = await db.runTransaction(async (tx) => {
    const room = (await tx.get(ref)).data();
    if (!room || room.status !== 'active') return [];
    const players = structuredClone(room.players);
    if (uid && players[uid]) players[uid].finished = true;
    const over = Object.values(players).every((p) => p.finished) || Date.now() >= room.endsAt.toMillis();
    if (!over) {
      if (uid) tx.update(ref, { [`players.${uid}.finished`]: true });
      return [];
    }
    const winnerIds = roomWinners(players);
    const users = winnerIds.length ? await tx.getAll(...winnerIds.map((id) => db.doc(`users/${id}`))) : [];
    const unlocks = [];
    for (const snap of users.filter((s) => s.exists)) {
      const user = snap.data();
      user.stats.roomsWon += 1;
      const unlocked = newAchievements(user, {});
      tx.update(snap.ref, {
        'stats.roomsWon': user.stats.roomsWon,
        ...(unlocked.length ? { badgeIds: FieldValue.arrayUnion(...unlocked.map((a) => a.id)) } : {}),
      });
      for (const a of unlocked) {
        tx.set(db.doc(`badges/${snap.id}_${a.id}`), { uid: snap.id, achievementId: a.id, unlockedAt: FieldValue.serverTimestamp() });
        unlocks.push({ uid: snap.id, a });
      }
    }
    for (const p of Object.values(players)) p.finished = true;
    tx.update(ref, { status: 'finished', players, winnerIds, finishedAt: FieldValue.serverTimestamp() });
    return unlocks;
  });
  for (const { uid: winner, a } of winners) {
    await notifyUser(winner, { type: 'achievement', title: 'Achievement unlocked', body: `${a.title}: ${a.description}`, route: '/achievements' });
  }
}

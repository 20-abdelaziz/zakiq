import { FieldValue } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import { logger } from 'firebase-functions/v2';
import { db } from './config.js';

/** Which user preference governs each notification type. */
const PREF = { achievement: 'achievements', streak: 'streak', weekly: 'weekly', room: 'events' };
const TOPIC = { daily: 'daily_challenge', new_quiz: 'new_quizzes', event: 'events' };
const onEmulator = () => process.env.FUNCTIONS_EMULATOR === 'true';

/** Stores an in-app notification and pushes it to the user's devices. */
export async function notifyUser(uid, { type, title, body, route = '/notifications' }) {
  const userRef = db.doc(`users/${uid}`);
  const user = (await userRef.get()).data();
  if (!user || user.notificationPrefs?.[PREF[type]] === false) return;
  await db.collection('notifications').add({ uid, type, title, body, route, createdAt: FieldValue.serverTimestamp() });

  if (onEmulator()) return; // FCM has no emulator.
  try {
    const tokens = await userRef.collection('tokens').get();
    if (tokens.empty) return;
    const response = await getMessaging().sendEachForMulticast({
      tokens: tokens.docs.map((d) => d.id),
      notification: { title, body },
      data: { type, route },
    });
    await Promise.all(response.responses.map((r, i) => {
      const dead = r.error?.code === 'messaging/registration-token-not-registered'
        || r.error?.code === 'messaging/invalid-registration-token';
      return dead ? tokens.docs[i].ref.delete() : null;
    }));
  } catch (error) {
    // A push failure must never undo the action that triggered it.
    logger.error('Push failed', { uid, type, error: error.message });
  }
}

/** One stored document for everybody, plus a topic push to devices that opted in. */
export async function broadcast({ type, title, body, route = '/notifications' }) {
  await db.collection('notifications').add({ uid: 'all', type, title, body, route, createdAt: FieldValue.serverTimestamp() });
  if (onEmulator()) return;
  try {
    await getMessaging().send({ topic: TOPIC[type], notification: { title, body }, data: { type, route } });
  } catch (error) {
    logger.error('Broadcast failed', { type, error: error.message });
  }
}

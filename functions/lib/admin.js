import { getAuth } from 'firebase-admin/auth';
import { HttpsError, onCall } from 'firebase-functions/v2/https';
import { callOptions } from './config.js';
import { requireAdmin, text } from './guard.js';
import { broadcast } from './notify.js';

/** The first admin is created with `npm run make-admin`; admins can then add others. */
export const setAdminRole = onCall(callOptions, async (request) => {
  const caller = requireAdmin(request);
  const email = text(request.data?.email, 'Email', { min: 3, max: 254 });
  if (typeof request.data?.admin !== 'boolean') throw new HttpsError('invalid-argument', 'admin must be true or false.');
  const target = await getAuth().getUserByEmail(email).catch(() => null);
  if (!target) throw new HttpsError('not-found', 'No account uses that email.');
  if (target.uid === caller && !request.data.admin) throw new HttpsError('failed-precondition', 'You cannot remove your own access.');
  if (request.data.admin && !target.emailVerified) {
    throw new HttpsError('failed-precondition', 'That person must verify their email address first.');
  }
  await getAuth().setCustomUserClaims(target.uid, { ...target.customClaims, admin: request.data.admin });
  return { ok: true };
});

export const sendAnnouncement = onCall(callOptions, async (request) => {
  requireAdmin(request);
  await broadcast({
    type: request.data?.newQuiz === true ? 'new_quiz' : 'event',
    title: text(request.data?.title, 'Title', { min: 3, max: 80 }),
    body: text(request.data?.body, 'Message', { min: 3, max: 240 }),
    route: request.data?.newQuiz === true ? '/explore' : '/notifications',
  });
  return { ok: true };
});

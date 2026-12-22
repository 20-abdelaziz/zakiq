import { HttpsError } from 'firebase-functions/v2/https';

export function requireAuth(request) {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Please sign in first.');
  return request.auth.uid;
}

export function isGuest(request) {
  const token = request.auth?.token;
  // A guest who links an email or Google account keeps the uid but gains an email.
  return token?.firebase?.sign_in_provider === 'anonymous' && !token.email;
}

export function requireMember(request) {
  const uid = requireAuth(request);
  if (isGuest(request)) throw new HttpsError('permission-denied', 'Create a free account to use this feature.');
  return uid;
}

export function requireAdmin(request) {
  const uid = requireAuth(request);
  if (request.auth.token.admin !== true) throw new HttpsError('permission-denied', 'Administrators only.');
  return uid;
}

export function text(value, field, { min = 0, max = 200 } = {}) {
  if (typeof value !== 'string') throw new HttpsError('invalid-argument', `${field} must be text.`);
  const trimmed = value.trim();
  if (trimmed.length < min || trimmed.length > max) {
    throw new HttpsError('invalid-argument', `${field} must be ${min} to ${max} characters.`);
  }
  return trimmed;
}

/** A document id supplied by a client. Rejects path separators. */
export function docId(value, field) {
  const id = text(value, field, { min: 1, max: 128 });
  if (!/^[A-Za-z0-9_-]+$/.test(id)) throw new HttpsError('invalid-argument', `${field} is not valid.`);
  return id;
}

export function username(value) {
  const name = text(value, 'Username', { min: 3, max: 20 });
  if (!/^[\p{L}\p{N}_]+$/u.test(name)) {
    throw new HttpsError('invalid-argument', 'Username can use letters, numbers and underscores only.');
  }
  return name;
}

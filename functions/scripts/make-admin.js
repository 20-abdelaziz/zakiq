/**
 * Grants the first administrator.
 *   Emulators: npm run make-admin -- --emulator --email you@example.com
 *   Real project: npm run make-admin -- --project <id> --email you@example.com
 */
import { parseArgs } from 'node:util';
import { initializeApp } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const { values } = parseArgs({ options: { emulator: { type: 'boolean' }, project: { type: 'string' }, email: { type: 'string' } } });
if (!values.email || !(values.emulator || values.project)) {
  console.error('Pass --email <address> and either --emulator or --project <id>.');
  process.exit(1);
}
if (values.emulator) process.env.FIREBASE_AUTH_EMULATOR_HOST ??= '127.0.0.1:9099';
initializeApp({ projectId: values.emulator ? 'demo-zakiq' : values.project });
const user = await getAuth().getUserByEmail(values.email);
await getAuth().setCustomUserClaims(user.uid, { ...user.customClaims, admin: true });
console.log(`${values.email} is now an administrator. They must sign out and in again.`);

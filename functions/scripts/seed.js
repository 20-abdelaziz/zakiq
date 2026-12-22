/**
 * Loads starter content. Safe to repeat: ids are fixed, so documents are updated in place.
 *   Emulators: npm run seed -- --emulator
 *   Real project: npm run seed -- --project <id> --bucket <bucket>
 *   (sign in first with: gcloud auth application-default login)
 */
import { readFileSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { parseArgs } from 'node:util';
import { initializeApp } from 'firebase-admin/app';
import { FieldValue, getFirestore } from 'firebase-admin/firestore';
import { getStorage } from 'firebase-admin/storage';
import { ACHIEVEMENTS } from '../lib/achievements.js';
import { CATEGORIES, QUIZZES } from '../seed/content.js';
import { buildSeed } from '../seed/build.js';

const { values } = parseArgs({ options: { emulator: { type: 'boolean' }, project: { type: 'string' }, bucket: { type: 'string' } } });
if (values.emulator) {
  process.env.FIRESTORE_EMULATOR_HOST ??= '127.0.0.1:8080';
  process.env.FIREBASE_STORAGE_EMULATOR_HOST ??= '127.0.0.1:9199';
}
const projectId = values.emulator ? 'demo-zakiq' : values.project;
if (!projectId) {
  console.error('Pass --emulator, or --project <id> [--bucket <bucket>].');
  process.exit(1);
}
const bucketName = values.bucket ?? `${projectId}.${values.emulator ? 'appspot.com' : 'firebasestorage.app'}`;
initializeApp({ projectId, storageBucket: bucketName });
const db = getFirestore();
const seed = buildSeed(CATEGORIES, QUIZZES);

const urls = {};
for (const image of seed.images) {
  const file = getStorage().bucket().file(`question_images/${image}`);
  const [exists] = await file.exists();
  // Reuse the existing token so re-seeding does not break URLs already in results.
  const token = (exists && (await file.getMetadata())[0].metadata?.firebaseStorageDownloadTokens) || randomUUID();
  await file.save(readFileSync(new URL(`../seed/images/${image}`, import.meta.url)), {
    contentType: 'image/png', metadata: { metadata: { firebaseStorageDownloadTokens: token } },
  });
  const host = values.emulator ? 'http://127.0.0.1:9199' : 'https://firebasestorage.googleapis.com';
  urls[image] = `${host}/v0/b/${bucketName}/o/question_images%2F${image}?alt=media&token=${token}`;
}

const writer = db.bulkWriter();
const put = (path, data) => writer.set(db.doc(path), data, { merge: true });
for (const { id, ...c } of seed.categories) put(`categories/${id}`, c);
for (const { id, ...q } of seed.quizzes) put(`quizzes/${id}`, { ...q, updatedAt: FieldValue.serverTimestamp() });
for (const { id, image, ...q } of seed.questions) put(`questions/${id}`, { ...q, imageUrl: image ? urls[image] : null });
for (const { id, ...a } of ACHIEVEMENTS) put(`achievements/${id}`, a);
put('app_settings/general', { aiEnabled: true, minSupportedBuild: 1 });
await writer.close();
console.log(`Seeded ${seed.categories.length} categories, ${seed.quizzes.length} quizzes, ${seed.questions.length} questions, ${ACHIEVEMENTS.length} achievements.`);

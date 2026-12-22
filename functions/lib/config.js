import { getApps, initializeApp } from 'firebase-admin/app';
import { getFirestore } from 'firebase-admin/firestore';

if (getApps().length === 0) initializeApp();

export const db = getFirestore();

/** Keep in sync with `functionsRegion` in lib/core/firebase_bootstrap.dart. */
export const REGION = 'europe-west1';

export const callOptions = { region: REGION, maxInstances: 20, memory: '256MiB' };

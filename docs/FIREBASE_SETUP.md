# Connecting ZakIQ to Firebase

The app, rules, indexes and functions are ready. A Firebase project does not exist yet: only its owner can create one.

## Try it first, without an account

Needs Node 22, Java 21 or newer, and the Firebase CLI. In the project folder:

```powershell
npm --prefix functions install
firebase emulators:start --project demo-zakiq
```

In a second terminal, load the starter content and run the app:

```powershell
npm --prefix functions run seed -- --emulator
flutter run --dart-define=USE_EMULATORS=true
```

On Android, calls to the emulators can take up to 30 seconds each. The Firebase
SDK first tries to register the device with Google, which refuses the demo
project. A real project does not have this delay. The web build does not either.

On a real phone add `--dart-define=EMULATOR_HOST=<your computer's LAN address>` and start the emulators with `"host": "0.0.0.0"` for each entry in `firebase.json`.

## Steps in the Firebase Console

1. Create a project. Choose the **Blaze** plan: Cloud Functions and Cloud Storage need it. Set a budget alert.
2. **Authentication > Sign-in method**: turn on Email/Password, Google and Anonymous.
3. **Firestore Database**: create it in `europe-west1`, in production mode. To use another region, change `REGION` in `functions/lib/config.js` and `functionsRegion` in `lib/core/firebase_bootstrap.dart` as well.
4. **Storage**: create the default bucket.
5. **Project settings > Your apps > Android**: add the SHA-1 and SHA-256 fingerprints of your debug and release keys. Google sign-in needs them. `cd android; ./gradlew signingReport` prints them.
6. **Cloud Messaging** (iOS only): upload an APNs key, and turn on Push Notifications in Xcode.
7. **App Check** (recommended before launch): register Play Integrity and App Attest. The app does not send App Check tokens yet, so do not enforce it before adding `firebase_app_check`.

## Steps in a terminal

```powershell
firebase login
dart pub global activate flutterfire_cli
flutterfire configure --project <project-id> --android-package-name com.zakiq.app --ios-bundle-id com.zakiq.app
```

`flutterfire configure` replaces `lib/firebase_options.dart` and adds `google-services.json`. The Android build turns on the Google Services and Crashlytics plugins once that file exists.

Store the key for the AI coach. It goes to Secret Manager and never into the app:

```powershell
firebase functions:secrets:set ANTHROPIC_API_KEY --project <project-id>
```

Create the key at https://platform.claude.com. The model is set in `functions/.env`. `claude-opus-5-6` requires 30-day data retention on the Anthropic account.

Publish rules, indexes and functions:

```powershell
firebase deploy --project <project-id>
```

Load the starter content (needs `gcloud auth application-default login`):

```powershell
npm --prefix functions run seed -- --project <project-id>
```

Sign up in the app, then make that account the first admin, and sign out and in again:

```powershell
npm --prefix functions run make-admin -- --project <project-id> --email <address>
```

## Release signing

Create `android/key.properties` with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`. Git ignores it. Without it, release builds use the debug key and Google Play rejects them.

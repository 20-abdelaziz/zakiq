<p align="center"><img src="assets/brand/logo.png" width="96" alt="ZakIQ logo"></p>
<h1 align="center">ZakIQ</h1>
<p align="center">A quiz app that learns what you find hard, then helps you beat it.<br>Flutter on the front, Firebase behind it.</p>

<p align="center">
  <img src="docs/screenshots/welcome.jpg" width="24%" alt="Welcome screen">
  <img src="docs/screenshots/home.jpg" width="24%" alt="Home with the daily challenge and recommended quizzes">
  <img src="docs/screenshots/quiz.jpg" width="24%" alt="A correct answer with its explanation">
  <img src="docs/screenshots/leaderboard.jpg" width="24%" alt="Weekly leaderboard">
</p>
<p align="center">
  <img src="docs/screenshots/explore.jpg" width="24%" alt="Ten subjects to explore">
  <img src="docs/screenshots/badges.jpg" width="24%" alt="Badges with progress">
  <img src="docs/screenshots/home-dark.jpg" width="24%" alt="Home in dark mode">
</p>

The screenshots use sample players on the local Firebase emulators.

## Demo

<p align="center">
  <a href="docs/demo.mp4"><img src="docs/demo.webp" width="300" alt="Demo video"></a>
  <br><sub>Play a quiz, earn XP and badges, and climb the leaderboard. Recorded with sample players on the local emulators. <a href="docs/demo.mp4">Watch the full-quality video</a></sub>
</p>

## Features

- **Quizzes:** 30 quizzes and 180 questions in 10 subjects. Multiple choice, true or false, and image questions, each with a timer and an explanation.
- **Reasons to come back:** a daily challenge, XP and levels, 15 badges, streaks, and weekly, monthly and all-time leaderboards.
- **Recommendations** based on how you did in each subject.
- **Rooms:** play the same quiz against friends with a six-letter code.
- **AI coach** that runs on the server, so no key ships with the app.
- **Voice control** in English and Arabic. The app's own text is in English.
- **Accounts:** email, Google or guest, with a profile photo and account deletion.
- **Admin dashboard** for quizzes, subjects, reports and players.
- Light and dark themes, phone and tablet layouts, large text, and relaxed timing.

| Tablet | Admin dashboard |
|---|---|
| ![Home on a tablet](docs/screenshots/tablet.jpg) | ![Admin overview](docs/screenshots/admin.jpg) |

## How it works

| Part | Built with |
|---|---|
| App | Flutter 3.29, Riverpod, go_router |
| Backend | Cloud Functions (Node 22), Firestore, Storage, Authentication |
| Monitoring and push | Crashlytics, Analytics, Cloud Messaging |

Cloud Functions do all the scoring. The correct answer reaches the device only after the player has answered, and security rules stop clients from writing scores, XP or badges.

```
lib/core       theme, router, shared widgets, Firebase start-up
lib/data       Firebase access and Riverpod providers
lib/domain     models and pure logic (levels, recommendations, voice commands)
lib/features   one folder per screen group
functions      Cloud Functions, starter content, backend tests
tool           generate_brand.py draws the logo and every icon
```

## Try it locally

No Firebase account is needed. Install these first:

- Flutter 3.29. On Windows, also turn on Developer Mode (`start ms-settings:developers`), which Flutter plugins need.
- Node 22
- Java 21 or later
- The Firebase CLI: `npm install -g firebase-tools`

Start the backend:

```powershell
cd functions
npm install
cd ..
firebase emulators:start --project demo-zakiq
```

Leave it running. In a second terminal, load the quizzes and start the app:

```powershell
npm --prefix functions run seed -- --emulator
flutter pub get
flutter run -d chrome --dart-define=USE_EMULATORS=true
```

For Android, drop `-d chrome`. Each action can take up to 30 seconds there, because Google refuses to register a device with the demo project. If the emulators report a timeout while loading the functions, set `$env:FUNCTIONS_DISCOVERY_TIMEOUT = 60` and start them again.

The data is gone when the emulators stop, so load the quizzes again each time.

To connect your own Firebase project, follow [docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md). The data model is in [docs/FIRESTORE.md](docs/FIRESTORE.md).

## Status

Tested on the Firebase emulators, in a browser and on an Android 9 virtual device. Google sign-in, push notifications and AI coach replies need a real Firebase project and have not been tested yet. Neither has iOS.

## Tests

```powershell
flutter analyze
flutter test
npm --prefix functions test
```

With the emulators running: `npm --prefix functions run test:rules` and `npm --prefix functions run test:e2e`.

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

You need Flutter, Node 22, Java 11 or later and the Firebase CLI. No Firebase account is needed.

```powershell
npm --prefix functions install
firebase emulators:start --project demo-zakiq
```

In a second terminal:

```powershell
npm --prefix functions run seed -- --emulator
flutter pub get
flutter run --dart-define=USE_EMULATORS=true
```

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

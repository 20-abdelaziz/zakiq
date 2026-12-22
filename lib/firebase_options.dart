import 'package:firebase_core/firebase_core.dart';

/// PLACEHOLDER. `flutterfire configure` replaces this file with the real
/// settings of your Firebase project. These demo values only work with the
/// local emulators (`--dart-define=USE_EMULATORS=true`).
///
/// The API key is not a real key. The Android SDK refuses to start calls unless
/// the text has the shape of one: "AIza" and 35 more characters.
class DefaultFirebaseOptions {
  static const FirebaseOptions currentPlatform = FirebaseOptions(
    apiKey: 'AIza-NOT-A-REAL-KEY-EMULATOR-ONLY-00000',
    appId: '1:1234567890:web:0123456789abcdef',
    messagingSenderId: '1234567890',
    projectId: 'demo-zakiq',
    storageBucket: 'demo-zakiq.appspot.com',
    authDomain: 'demo-zakiq.firebaseapp.com',
  );
}

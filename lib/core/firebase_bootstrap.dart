import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../firebase_options.dart';

/// Keep in sync with `REGION` in functions/lib/config.js.
const functionsRegion = 'europe-west1';

const useEmulators = bool.fromEnvironment('USE_EMULATORS');
const _emulatorHost = String.fromEnvironment('EMULATOR_HOST');

/// True once `flutterfire configure` has replaced the placeholder options.
bool get hasRealProject =>
    !DefaultFirebaseOptions.currentPlatform.projectId.startsWith('demo-');

FirebaseFunctions get functions =>
    FirebaseFunctions.instanceFor(region: functionsRegion);

/// Crashlytics supports Android, iOS and macOS only.
bool get _crashReporting => !kIsWeb && !useEmulators && !kDebugMode;

/// Returns false when no Firebase project has been connected yet.
Future<bool> initFirebase() async {
  if (!hasRealProject && !useEmulators) return false;
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  if (useEmulators) {
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final host =
        _emulatorHost.isNotEmpty
            ? _emulatorHost
            : android
            ? '10.0.2.2'
            : '127.0.0.1';
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    functions.useFunctionsEmulator(host, 5001);
    await FirebaseStorage.instance.useStorageEmulator(host, 9199);
  } else {
    unawaited(FirebaseAnalytics.instance.logAppOpen());
  }

  if (!kIsWeb) {
    await FirebaseCrashlytics.instance.setCrashlyticsCollectionEnabled(
      _crashReporting,
    );
  }
  if (_crashReporting) {
    FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
  }
  return true;
}

/// Analytics without personal data. Silent in emulator runs.
void track(String event, [Map<String, Object>? parameters]) {
  if (useEmulators || !hasRealProject) return;
  unawaited(
    FirebaseAnalytics.instance.logEvent(name: event, parameters: parameters),
  );
}

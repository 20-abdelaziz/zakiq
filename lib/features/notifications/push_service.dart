// The server sends to registration tokens, which firebase-admin 13 supports.
// Its replacement, installation ids, needs a newer server SDK.
// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/firebase_bootstrap.dart';
import '../../data/providers.dart';

/// Broadcast preferences map to FCM topics; the rest are checked by the server.
const _topics = {'daily': 'daily_challenge', 'newQuizzes': 'new_quizzes', 'events': 'events'};

/// Push is available on Android and iOS with a real project. FCM has no emulator.
bool get pushSupported => !kIsWeb && !useEmulators && hasRealProject && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class PushService {
  final _messaging = FirebaseMessaging.instance;
  StreamSubscription<String>? _refresh;
  String? _token;

  Future<bool> get allowed async => (await _messaging.getNotificationSettings()).authorizationStatus == AuthorizationStatus.authorized;

  /// Asks for permission. Call only after the user chose to turn reminders on.
  Future<bool> request() async => (await _messaging.requestPermission()).authorizationStatus == AuthorizationStatus.authorized;

  Future<void> register(String uid, Map<String, bool> prefs) async {
    if (!await allowed) return;
    final token = await _messaging.getToken();
    if (token != null) await _save(uid, token);
    await _refresh?.cancel();
    _refresh = _messaging.onTokenRefresh.listen((t) => _save(uid, t));
    for (final t in _topics.entries) {
      await setTopic(t.key, prefs[t.key] ?? true);
    }
  }

  Future<void> _save(String uid, String token) {
    _token = token;
    return FirebaseFirestore.instance.doc('users/$uid/tokens/$token').set({'platform': defaultTargetPlatform.name, 'updatedAt': FieldValue.serverTimestamp()});
  }

  Future<void> setTopic(String pref, bool on) async {
    final topic = _topics[pref];
    if (topic == null) return;
    on ? await _messaging.subscribeToTopic(topic) : await _messaging.unsubscribeFromTopic(topic);
  }

  /// Run before signing out, while the user may still delete the token.
  Future<void> unregister(String uid) async {
    await _refresh?.cancel();
    if (_token != null) await FirebaseFirestore.instance.doc('users/$uid/tokens/$_token').delete();
    await _messaging.deleteToken(); // Also drops every topic subscription.
    _token = null;
  }
}

final pushProvider = Provider<PushService?>((_) => pushSupported ? PushService() : null);

Future<void> signOutEverywhere(WidgetRef ref) async {
  final uid = ref.read(uidProvider);
  final push = ref.read(pushProvider);
  if (push != null && uid != null) {
    try {
      await push.unregister(uid).timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Push token not removed: $e');
    }
  }
  await ref.read(authServiceProvider).signOut();
}

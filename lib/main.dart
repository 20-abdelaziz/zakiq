import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/firebase_bootstrap.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'data/providers.dart';
import 'features/auth/auth_screens.dart';
import 'features/notifications/notifications_screen.dart' show isSafeRoute;
import 'features/notifications/push_service.dart';
import 'features/voice/voice_controller.dart' show voiceNavigate;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final connected = await initFirebase();
  runApp(ProviderScope(overrides: [prefsProvider.overrideWithValue(prefs)], child: connected ? const ZakiqApp() : const _SetupApp()));
}

class _SetupApp extends StatelessWidget {
  const _SetupApp();

  @override
  Widget build(BuildContext context) => MaterialApp(title: Brand.name, theme: buildTheme(Brightness.light), darkTheme: buildTheme(Brightness.dark), home: const SetupRequiredScreen());
}

class ZakiqApp extends ConsumerStatefulWidget {
  const ZakiqApp({super.key});

  @override
  ConsumerState<ZakiqApp> createState() => _ZakiqAppState();
}

class _ZakiqAppState extends ConsumerState<ZakiqApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _subscriptions = <StreamSubscription<Object?>>[];

  @override
  void initState() {
    super.initState();
    // Creates or refreshes the server profile on every sign-in.
    ref.listenManual(profileReadyProvider, (_, _) {});
    if (ref.read(pushProvider) case final push?) _startPush(push);
  }

  void _startPush(PushService push) {
    ref.listenManual(userProvider.select((u) => u.valueOrNull?.uid), (_, uid) {
      final user = ref.read(userProvider).valueOrNull;
      if (uid != null && user != null) {
        push.register(uid, user.notificationPrefs).catchError((Object e) => debugPrint('Push not registered: $e'));
      }
    }, fireImmediately: true);
    _subscriptions
      ..add(FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n == null) return;
        final route = m.data['route'];
        _messenger.currentState?.showSnackBar(SnackBar(
          content: Text('${n.title ?? ''}\n${n.body ?? ''}'.trim()),
          action: route is String && isSafeRoute(route) ? SnackBarAction(label: 'Open', onPressed: () => _open(m)) : null,
        ));
      }))
      ..add(FirebaseMessaging.onMessageOpenedApp.listen(_open));
    FirebaseMessaging.instance.getInitialMessage().then((m) {
      if (m != null) _open(m);
    });
  }

  /// Waits for sign-in on a cold start, then opens the screen above Home so
  /// there is always a way back.
  void _open(RemoteMessage message) {
    final route = message.data['route'];
    if (route is! String || !isSafeRoute(route)) return;
    late final ProviderSubscription<SessionStage> stage;
    stage = ref.listenManual(sessionStageProvider, (_, now) {
      if (now != SessionStage.guest && now != SessionStage.member) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stage.close();
        if (!mounted) return;
        ref.read(routerProvider).go('/home');
        voiceNavigate?.call(route);
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    for (final s in _subscriptions) {
      s.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: Brand.name, debugShowCheckedModeBanner: false, scaffoldMessengerKey: _messenger,
    theme: buildTheme(Brightness.light), darkTheme: buildTheme(Brightness.dark),
    themeMode: ThemeMode.values.asNameMap()[ref.watch(themeModeProvider)] ?? ThemeMode.system,
    routerConfig: ref.watch(routerProvider),
  );
}

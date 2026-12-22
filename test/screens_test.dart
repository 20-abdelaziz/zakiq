import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zakiq/core/router.dart';
import 'package:zakiq/core/theme.dart';
import 'package:zakiq/data/admin.dart';
import 'package:zakiq/data/providers.dart';
import 'package:zakiq/domain/models.dart';
import 'package:zakiq/features/voice/voice_controller.dart';

import 'fakes.dart';

const sizes = {'small phone': Size(320, 568), 'phone': Size(412, 915), 'landscape phone': Size(844, 390), 'tablet': Size(1024, 768)};

final user = AppUser.fromJson('me', {
  'username': 'Curious_learner_2026', 'fullName': 'A Learner', 'bio': 'I like planets, maps and hard questions.', 'xp': 1250, 'level': 5, 'streak': 3, 'longestStreak': 9,
  'lastActiveDate': dayKey(DateTime.now()), 'badgeIds': ['first'], 'stats': {'quizzesCompleted': 14, 'correctAnswers': 60, 'questionsAnswered': 80},
  'voiceAccess': {'method': 'accessible'}, 'notificationPrefs': {'daily': true},
});
const categories = [Category(id: 'science', name: 'Science', description: 'How the world works'), Category(id: 'general', name: 'General Knowledge', description: 'A bit of everything'), Category(id: 'programming', name: 'Programming')];
const quizzes = [
  Quiz(id: 'planets', title: 'Planets and moons', categoryId: 'science', questionCount: 6, questionsPerPlay: 6),
  Quiz(id: 'atoms', title: 'Atoms, molecules and other small things', categoryId: 'science', difficulty: Difficulty.medium, questionCount: 6, questionsPerPlay: 6),
  Quiz(id: 'facts', title: 'Everyday facts', categoryId: 'general', questionCount: 6, questionsPerPlay: 6),
];
final result = QuizResult.fromJson('r', {
  'uid': 'me', 'username': 'Curious_learner_2026', 'title': 'Planets and moons', 'quizId': 'planets', 'categoryId': 'science', 'correct': 1, 'total': 2, 'percent': 50, 'points': 100, 'xp': 80, 'level': 5, 'levelBefore': 5,
  'streak': 3, 'durationMs': 24000, 'createdAt': Timestamp.now(), 'xpParts': {'base': 50, 'streak': 30},
  'review': [for (final picked in ['a', 'b']) {'id': 'q$picked', 'text': 'Which planet is the hottest?', 'type': 'multiple_choice', 'options': [for (final o in options) o.toJson()], 'optionId': picked, 'isCorrect': picked == 'b', 'correctOptionId': 'b', 'points': 100, 'explanation': 'Its thick air traps heat.'}],
});
Map<String, Object> _player(String name, int score) => {'username': name, 'score': score, 'correct': 2, 'answered': 3, 'finished': false};
final room = Room.fromJson({
  'code': 'ABC234', 'hostId': 'me', 'quizTitle': 'Planets and moons', 'status': 'waiting', 'total': 6, 'secondsPerQuestion': 20, 'players': {'me': _player('Curious_learner_2026', 300), 'you': _player('Rival', 200)},
});
final entries = [for (var i = 0; i < 12; i++) LeaderEntry.fromJson(i == 4 ? 'me' : 'p$i', {'username': 'Player_with_long_name$i', 'xp': 2000 - i * 100, 'level': 5})];

late SharedPreferences prefs;

Future<ProviderContainer> open(WidgetTester tester, String route, {Size size = const Size(412, 915), double textScale = 1, bool stillAnimations = false, FakeBackend? backend, FakeVoiceEngine? voice, bool admin = false, AppUser? as, FakeAuthService? auth}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: stillAnimations);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final fake = backend ?? FakeBackend();
  final player = as ?? user;
  final container = ProviderContainer(
    overrides: [
      prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(fake), profileServiceProvider.overrideWithValue(FakeProfileService(fake)),
      if (auth != null) authServiceProvider.overrideWithValue(auth),
      voiceEngineProvider.overrideWithValue(voice ?? FakeVoiceEngine()),
      sessionStageProvider.overrideWithValue(player.isGuest ? SessionStage.guest : SessionStage.member),
      authProvider.overrideWith((_) => Stream.value(null)), uidProvider.overrideWithValue('me'), profileReadyProvider.overrideWith((_) async {}),
      userProvider.overrideWith((_) => Stream.value(player)), isAdminProvider.overrideWith((_) async => admin),
      categoriesProvider.overrideWith((_) => Stream.value(categories)), quizzesProvider.overrideWith((_) => Stream.value(quizzes)),
      progressProvider.overrideWith((_) => Stream.value(const Progress(categories: {'science': CategoryProgress(20, 9, timeMs: 160000)}, bestByQuiz: {'planets': 50}))),
      resultsProvider.overrideWith((_) => Stream.value([result])), resultProvider.overrideWith((_, _) async => result),
      achievementsProvider.overrideWith((_) => Stream.value([Achievement.fromJson('first', {'title': 'First steps', 'description': 'Finish your first quiz', 'metric': 'quizzesCompleted', 'threshold': 1}), Achievement.fromJson('fifty', {'title': 'Half a hundred', 'description': 'Finish fifty quizzes', 'metric': 'quizzesCompleted', 'threshold': 50})])),
      badgeDatesProvider.overrideWith((_) => Stream.value({'first': DateTime.now()})),
      dailyProvider.overrideWith((_) async => DailyChallenge.fromJson({'date': dayKey(DateTime.now()), 'title': 'Daily challenge', 'questionCount': 10, 'secondsPerQuestion': 20, 'bonusXp': 50})),
      notificationsProvider.overrideWith((_) => Stream.value([AppNotification.fromJson('n', {'type': 'achievement', 'title': 'Badge unlocked', 'body': 'You earned First steps.', 'route': '/achievements', 'uid': 'me', 'createdAt': Timestamp.now()})])),
      leaderboardProvider.overrideWith((_, _) => Stream.value(entries)), myRankProvider.overrideWith((_, _) async => 5), roomProvider.overrideWith((_, _) => Stream.value(room)),
      adminCountsProvider.overrideWith((_) async => {'Players': 12, 'Open reports': 1}), adminQuizzesProvider.overrideWith((_) => Stream.value(quizzes)),
      adminResultsProvider.overrideWith((_, _) => Stream.value([result])), quizPerformanceProvider.overrideWith((_, _) async => const QuizPerformance(4, 62.5)),
    ],
  );
  addTearDown(container.dispose);
  // The real session stage already waits for this.
  container.listen(userProvider, (_, _) {});
  await container.read(userProvider.future);
  final router = container.read(routerProvider);
  router.go(route);
  await tester.pumpWidget(UncontrolledProviderScope(container: container, child: MaterialApp.router(theme: buildTheme(Brightness.light), routerConfig: router)));
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 120));
  }
  // Leave no timers behind.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  return container;
}

String location(WidgetTester tester) => GoRouter.of(tester.element(find.byType(Scaffold).last)).state.uri.toString();

void main() {
  useBrandFont = false;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  // An overflow or build error fails the test on its own.
  const routes = {
    '/home': 'Planets and moons', '/explore': 'Science', '/explore?category=science': 'Planets and moons', '/rooms': 'Create a room', '/rooms/ABC234': 'Start the game', '/leaderboard': 'Player_with_long_name0',
    '/profile': 'Curious_learner_2026', '/profile/edit': 'Save changes', '/settings': 'Appearance', '/achievements': 'First steps', '/notifications': 'Badge unlocked', '/coach': 'Science',
    '/quiz/planets': 'Planets and moons', '/play/quiz/planets': 'Mars', '/result/r': 'Planets and moons', '/voice-setup': '', '/admin': 'Players',
  };
  for (final MapEntry(key: device, value: size) in sizes.entries) {
    for (final MapEntry(key: route, value: text) in routes.entries) {
      testWidgets('$route fits a $device', (tester) async {
        await open(tester, route, size: size, admin: true);
        if (text.isNotEmpty) expect(find.textContaining(text), findsWidgets);
      });
    }
  }
  for (final route in routes.keys) {
    testWidgets('$route survives large text', (tester) => open(tester, route, textScale: 1.8, admin: true));
  }

  testWidgets('sign-in, sign-up and welcome fit every size', (tester) async {
    final guest = AppUser.fromJson('me', {'username': 'Guest', 'isGuest': true, 'level': 1});
    for (final size in sizes.values) {
      for (final route in ['/sign-in', '/sign-up', '/reset-password', '/rooms', '/home', '/profile']) {
        await open(tester, route, size: size, as: guest);
        expect(tester.takeException(), isNull, reason: '$route at $size');
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('answering shows the ruling, the right answer and why', (tester) async {
    final backend = FakeBackend();
    await open(tester, '/play/quiz/planets', backend: backend);
    await tester.tap(find.text('Mars'));
    await tester.pumpAndSettle();
    expect(backend.calls, contains('answer q0 a'));
    expect(find.textContaining('Its thick air traps heat.'), findsOneWidget);
    await tester.tap(find.text('Next question'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Question number 2'), findsOneWidget);
    await tester.tap(find.text('Venus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See my score'));
    await tester.pump(const Duration(seconds: 2));
    expect(location(tester), '/result/r');
  });

  for (final still in [false, true]) {
    testWidgets('the clock runs in real time with animations ${still ? 'off' : 'on'}', (tester) async {
      final backend = FakeBackend();
      await open(tester, '/play/quiz/planets', backend: backend, stillAnimations: still);
      await tester.pump(const Duration(seconds: 15));
      expect(backend.calls.where((c) => c.startsWith('answer')), isEmpty);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 100));
      expect(backend.calls, contains('answer q0 null'));
    });
  }

  testWidgets('a quiz can be answered by voice', (tester) async {
    final backend = FakeBackend(), engine = FakeVoiceEngine();
    final container = await open(tester, '/play/quiz/planets', backend: backend, voice: engine);
    await container.read(voiceProvider).listen();
    await tester.pump();
    expect(find.text('Listening'), findsOneWidget);
    engine.hear('option B');
    await tester.pump(const Duration(milliseconds: 300));
    expect(backend.calls, contains('answer q0 b'));
    expect(engine.spoken.last, contains('Correct'));
    engine.hear('next');
    await tester.pump(const Duration(milliseconds: 300));
    expect(engine.spoken.last, contains('Question 2'));
  });

  testWidgets('voice commands reach the visible tab only', (tester) async {
    final engine = FakeVoiceEngine();
    final container = await open(tester, '/home', voice: engine);
    final voice = container.read(voiceProvider);
    Future<void> say(String s) async {
      await voice.listen();
      engine.hear(s);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await say('open the leaderboard');
    expect(location(tester), '/leaderboard');
    await say('read');
    final board = engine.spoken.last;
    await say('go home');
    await say('read');
    expect(engine.spoken.last, isNot(board));
    expect(location(tester), '/home');
  });

  testWidgets('leaving a quiz asks first', (tester) async {
    await open(tester, '/play/quiz/planets');
    await tester.tap(find.byTooltip('Leave quiz'));
    await tester.pumpAndSettle(const Duration(milliseconds: 50), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3)).catchError((_) => 0);
    expect(find.text('Leave this quiz?'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(location(tester), '/home');
  });

  testWidgets('the keyboard submits sign-in once the form is valid', (tester) async {
    final auth = FakeAuthService(FakeBackend());
    await open(tester, '/sign-in', auth: auth, as: AppUser.fromJson('me', {'username': 'Guest', 'isGuest': true, 'level': 1}));
    await tester.enterText(find.byType(TextFormField).last, 'secret');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(auth.signIns, isEmpty, reason: 'the email is missing');
    await tester.enterText(find.byType(TextFormField).first, 'a@example.com');
    await tester.showKeyboard(find.byType(TextFormField).last);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(auth.signIns, ['a@example.com']);
  });

  testWidgets('the admin page stays shut for players', (tester) async {
    await open(tester, '/admin');
    expect(find.text('Admins only'), findsOneWidget);
  });

  testWidgets('the coach narrows down real quizzes from four answers', (tester) async {
    final backend = FakeBackend();
    await open(tester, '/coach', backend: backend);
    for (final choice in ['Science', 'Beginner', 'Easy', '5 minutes']) {
      await tester.tap(find.widgetWithText(ActionChip, choice));
      await tester.pump(const Duration(milliseconds: 400));
    }
    expect(find.text('Planets and moons'), findsOneWidget);
    expect(find.text('Everyday facts'), findsNothing);
    expect(backend.calls, isEmpty, reason: 'works without the AI service');
  });

  testWidgets('a failed quiz start can be retried', (tester) async {
    final backend = FakeBackend()..failNext = true;
    await open(tester, '/play/quiz/planets', backend: backend);
    await tester.tap(find.text('Try again'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Mars'), findsOneWidget);
  });
}

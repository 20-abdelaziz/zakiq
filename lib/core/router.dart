import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/backend.dart';
import '../data/providers.dart';
import '../domain/models.dart';
import '../features/admin/admin_screen.dart';
import '../features/auth/auth_screens.dart';
import '../features/coach/coach_screen.dart';
import '../features/explore/explore_screen.dart';
import '../features/home/home_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/profile/achievements_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/profile/settings_screen.dart';
import '../features/quiz/quiz_detail_screen.dart';
import '../features/quiz/quiz_screen.dart';
import '../features/quiz/result_screen.dart';
import '../features/ranks/leaderboard_screen.dart';
import '../features/rooms/rooms_screens.dart';
import '../features/voice/voice_controller.dart';
import '../features/voice/voice_setup_screen.dart';
import '../features/voice/voice_widgets.dart';

const _public = {'/welcome', '/sign-in', '/sign-up', '/reset-password'};
const _tabs = {'/home', '/explore', '/rooms', '/leaderboard', '/profile'};

enum SessionStage { loading, signedOut, preparing, guest, member }

final sessionStageProvider = Provider<SessionStage>((ref) {
  final auth = ref.watch(authProvider);
  if (auth.isLoading && !auth.hasValue) return SessionStage.loading;
  if (auth.valueOrNull == null) return SessionStage.signedOut;
  final user = ref.watch(userProvider).valueOrNull;
  if (user == null) return SessionStage.preparing;
  return user.isGuest ? SessionStage.guest : SessionStage.member;
});

/// Where a visitor should be instead, or null to stay.
String? redirectFor(SessionStage stage, Uri uri) {
  final path = uri.path;
  switch (stage) {
    case SessionStage.loading || SessionStage.preparing:
      // The form shows its own progress and errors.
      if (path == '/preparing') return null;
      return _public.contains(path) || path == '/' ? '/preparing' : Uri(path: '/preparing', queryParameters: {'from': '$uri'}).toString();
    case SessionStage.signedOut:
      return _public.contains(path) ? null : '/welcome';
    case SessionStage.guest:
      if (path == '/preparing') return uri.queryParameters['from'] ?? '/home';
      return path == '/welcome' || path == '/' ? '/home' : null;
    case SessionStage.member:
      if (path == '/preparing') return uri.queryParameters['from'] ?? '/home';
      return _public.contains(path) || path == '/' ? '/home' : null;
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.onDispose(refresh.dispose);
  ref.listen(sessionStageProvider, (_, _) => refresh.value++);

  GoRoute page(String path, Widget Function(GoRouterState s) build) => GoRoute(path: path, builder: (_, s) => build(s));
  StatefulShellBranch tab(String path, Widget Function(GoRouterState s) build) => StatefulShellBranch(routes: [page(path, build)]);

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: refresh,
    redirect: (_, s) => redirectFor(ref.read(sessionStageProvider), s.uri),
    errorBuilder: (context, _) => Scaffold(body: Center(child: TextButton(onPressed: () => context.go('/home'), child: const Text('This page does not exist. Go home')))),
    routes: [
      page('/', (_) => const PreparingScreen()),
      page('/preparing', (_) => const PreparingScreen()),
      page('/welcome', (_) => const WelcomeScreen()),
      page('/sign-in', (_) => const AuthFormScreen(AuthMode.signIn)),
      page('/sign-up', (_) => const AuthFormScreen(AuthMode.signUp)),
      page('/reset-password', (_) => const AuthFormScreen(AuthMode.reset)),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(shell),
        branches: [
          tab('/home', (_) => const HomeScreen()),
          tab('/explore', (s) => ExploreScreen(categoryId: s.uri.queryParameters['category'])),
          tab('/rooms', (_) => const RoomsScreen()),
          tab('/leaderboard', (_) => const LeaderboardScreen()),
          tab('/profile', (_) => const ProfileScreen()),
        ],
      ),
      page('/rooms/:code', (s) => RoomScreen(s.pathParameters['code']!.toUpperCase())),
      page('/profile/edit', (_) => const EditProfileScreen()),
      page('/settings', (_) => const SettingsScreen()),
      page('/achievements', (_) => const AchievementsScreen()),
      page('/notifications', (_) => const NotificationsScreen()),
      page('/coach', (s) {
        final extra = s.extra;
        return CoachScreen(resultId: s.uri.queryParameters['result'], questionId: s.uri.queryParameters['question'], questionText: extra is String ? extra : null);
      }),
      page('/quiz/:id', (s) => QuizDetailScreen(s.pathParameters['id']!)),
      page('/play/daily', (_) => const QuizScreen(QuizLaunch.daily())),
      page('/play/quiz/:id', (s) => QuizScreen(QuizLaunch.quiz(s.pathParameters['id']!))),
      page('/play/room/:code', (s) => QuizScreen(QuizLaunch.room(s.pathParameters['code']!))),
      page('/result/:id', (s) {
        final extra = s.extra;
        return ResultScreen(s.pathParameters['id']!, unlocked: extra is List<Achievement> ? extra : const []);
      }),
      page('/voice-setup', (_) => const VoiceSetupScreen()),
      page('/admin', (_) => const AdminScreen()),
    ],
  );

  voiceNavigate = (location) {
    if (location == 'back') {
      router.canPop() ? router.pop() : router.go('/home');
    } else if (_tabs.contains(Uri.parse(location).path)) {
      router.go(location);
    } else if (router.state.uri.path.startsWith('/play/')) {
      router.pushReplacement(location);
    } else {
      router.push(location);
    }
  };
  ref.onDispose(router.dispose);
  return router;
});

class AppShell extends ConsumerWidget {
  const AppShell(this.shell, {super.key});
  final StatefulNavigationShell shell;

  static const _items = [
    (Icons.home_outlined, Icons.home, 'Home'), (Icons.explore_outlined, Icons.explore, 'Explore'), (Icons.groups_outlined, Icons.groups, 'Together'),
    (Icons.leaderboard_outlined, Icons.leaderboard, 'Ranks'), (Icons.person_outline, Icons.person, 'Profile'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    void select(int i) => shell.goBranch(i, initialLocation: i == shell.currentIndex);
    return Scaffold(
      floatingActionButton: const VoiceButton(),
      body: wide
          ? Row(
              children: [
                SafeArea(
                  child: LayoutBuilder(
                    builder: (_, box) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: box.maxHeight),
                        child: IntrinsicHeight(
                          child: NavigationRail(
                            selectedIndex: shell.currentIndex, onDestinationSelected: select, labelType: NavigationRailLabelType.all,
                            destinations: [for (final (icon, active, label) in _items) NavigationRailDestination(icon: Icon(icon), selectedIcon: Icon(active), label: Text(label))],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: shell),
              ],
            )
          : shell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const VoiceBar(),
          if (!wide)
            NavigationBar(
              selectedIndex: shell.currentIndex, onDestinationSelected: select,
              destinations: [for (final (icon, active, label) in _items) NavigationDestination(icon: Icon(icon), selectedIcon: Icon(active), label: label)],
            ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/levels.dart';
import '../../domain/models.dart';
import '../profile/achievements_screen.dart';
import '../quiz/result_screen.dart';
import '../ranks/leaderboard_screen.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).valueOrNull;
    if (user == null) return const Center(child: BrandLoader());
    final unread = ref.watch(unreadProvider);
    final streak = user.currentStreak(DateTime.now());
    final recommendations = ref.watch(recommendationsProvider);
    final results = ref.watch(resultsProvider).valueOrNull ?? const [];
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final main = <Widget>[
      const DailyCard(),
      if (user.isGuest) const _GuestBanner(),
      const SectionTitle('Picked for you'),
      if (recommendations == null)
        const SizedBox(height: 120, child: Center(child: BrandLoader(size: 40)))
      else if (recommendations.isEmpty)
        const Text('You have mastered everything here. New quizzes are on the way.')
      else
        for (final r in recommendations.take(3)) Padding(padding: const EdgeInsets.only(bottom: 10), child: QuizTile(r.quiz, reason: r.reason)),
      OutlinedButton.icon(onPressed: () => context.push('/coach'), icon: const Icon(Icons.auto_awesome_outlined), label: const Text('Help me choose a quiz')),
      SectionTitle('Subjects', action: 'See all', onAction: () => context.go('/explore')),
      const CategoryGrid(limit: 6),
    ];
    final side = <Widget>[
      SectionTitle('This week', action: 'Leaderboard', onAction: () => context.go('/leaderboard')),
      const LeaderPreview(),
      SectionTitle('Next badge', action: 'All badges', onAction: () => context.push('/achievements')),
      const NextBadge(),
      if (results.isNotEmpty) ...[
        const SectionTitle('Recent activity'),
        Card(child: Column(children: [for (final r in results.take(4)) ResultTile(r)])),
      ],
    ];

    return VoiceScope(
      surface: VoiceSurface(
        describe: (ar) => ar
            ? 'مرحبًا ${user.username}. أنت في المستوى ${user.level}، وسلسلتك $streak يوم. قل: التحدي اليومي، أو ابدأ علوم.'
            : 'Hello ${user.username}. You are level ${user.level} with a $streak day streak. Say daily challenge, or start science.',
      ),
      child: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(dailyProvider.future),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 96),
            children: [
              Constrained(
                maxWidth: wide ? 1100 : 720,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        InkWell(customBorder: const CircleBorder(), onTap: () => context.go('/profile'), child: Semantics(label: 'Your profile', button: true, child: Avatar(name: user.username, url: user.photoUrl, size: 48))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Hello, ${user.fullName.isEmpty ? user.username : user.fullName}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleLarge),
                              Text(streak > 0 ? '$streak-day streak' : 'Play today to start a streak', style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: unread == 0 ? 'Notifications' : 'Notifications, $unread new',
                          onPressed: () => context.push('/notifications'),
                          icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    LevelStrip(user),
                    const SizedBox(height: 16),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: main)),
                          const SizedBox(width: 28),
                          Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: side)),
                        ],
                      )
                    else ...[...main, ...side],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LevelStrip extends StatelessWidget {
  const LevelStrip(this.user, {super.key});
  final AppUser user;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12,
        children: [
          Text('Level ${user.level}, ${levelTitle(user.level)}', style: context.text.titleSmall),
          Text('${xpToNextLevel(user.xp)} XP to level ${user.level + 1}', style: context.text.bodySmall),
        ],
      ),
      const SizedBox(height: 8),
      ProgressBar(levelProgress(user.xp), color: Brand.saffron, label: 'Level progress'),
    ],
  );
}

/// Today's challenge, with a countdown to the next one.
class DailyCard extends ConsumerStatefulWidget {
  const DailyCard({super.key});

  @override
  ConsumerState<DailyCard> createState() => _DailyCardState();
}

class _DailyCardState extends ConsumerState<DailyCard> {
  late final Timer _tick;
  String _day = dayKey(DateTime.now());

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      final today = dayKey(DateTime.now());
      if (today != _day) ref.invalidate(dailyProvider);
      setState(() => _day = today);
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final daily = ref.watch(dailyProvider);
    final done = ref.watch(userProvider).valueOrNull?.lastDailyDate == _day;
    final now = DateTime.now().toUtc();
    final left = DateTime.utc(now.year, now.month, now.day + 1).difference(now);
    final white = context.text.bodyMedium?.copyWith(color: Colors.white.withValues(alpha: 0.9));
    return Container(
      decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(right: -34, bottom: -44, child: Opacity(opacity: 0.2, child: Image.asset('assets/brand/mark_light.png', width: 190, excludeFromSemantics: true))),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Today's challenge", style: context.text.headlineSmall?.copyWith(color: Colors.white)),
                const SizedBox(height: 6),
                daily.when(
                  data: (d) => Text(done ? 'Done for today. The next one opens in ${left.inHours} h ${left.inMinutes % 60} min.' : '${d.questionCount} questions from every subject, for ${d.bonusXp} bonus XP. ${left.inHours} h ${left.inMinutes % 60} min left.', style: white),
                  loading: () => Text('Getting it ready', style: white),
                  error: (_, _) => Text('It could not be loaded. Pull down to try again.', style: white),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: Brand.saffron, foregroundColor: Brand.ink, disabledBackgroundColor: Colors.white24, disabledForegroundColor: Colors.white),
                  onPressed: done || !daily.hasValue ? null : () => context.push('/play/daily'),
                  child: Text(done ? 'Completed' : 'Play now'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestBanner extends StatelessWidget {
  const _GuestBanner();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TapCard(
      onTap: () => context.push('/sign-up'),
      child: Row(
        children: [
          Icon(Icons.person_add_alt, color: context.colors.primary),
          const SizedBox(width: 14),
          const Expanded(child: Text('Create an account to keep your progress and join the leaderboards.')),
          const Icon(Icons.chevron_right),
        ],
      ),
    ),
  );
}

class CategoryGrid extends ConsumerWidget {
  const CategoryGrid({super.key, this.limit, this.onSelected});
  final int? limit;
  final void Function(Category)? onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    ref.watch(categoriesProvider),
    onRetry: () => ref.invalidate(categoriesProvider),
    builder: (all) {
      final progress = ref.watch(progressProvider).valueOrNull;
      return LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final columns = (box.maxWidth / (165 * scale)).floor().clamp(1, 5);
          final width = (box.maxWidth - 10 * (columns - 1)) / columns;
          return Wrap(
            spacing: 10, runSpacing: 10,
            children: [
              for (final c in all.take(limit ?? all.length))
                SizedBox(
                  width: width,
                  child: TapCard(
                    padding: const EdgeInsets.all(14),
                    onTap: () => onSelected == null ? context.go('/explore?category=${c.id}') : onSelected!(c),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CategoryBadge(c),
                        const SizedBox(height: 12),
                        Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                        Text(
                          switch (progress?.categories[c.id]) { null => 'Not tried yet', final p => '${(p.accuracy * 100).round()}% correct' },
                          style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}

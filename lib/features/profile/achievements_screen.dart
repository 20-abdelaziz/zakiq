import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../quiz/result_screen.dart';

class AchievementsScreen extends ConsumerWidget {
  const AchievementsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).valueOrNull;
    final dates = ref.watch(badgeDatesProvider).valueOrNull ?? const {};
    return Scaffold(
      appBar: AppBar(title: const Text('Badges')),
      body: user == null
          ? const Center(child: BrandLoader())
          : AsyncView(
              ref.watch(achievementsProvider),
              onRetry: () => ref.invalidate(achievementsProvider),
              builder: (all) {
                final progress = ref.watch(progressProvider).valueOrNull ?? const Progress();
                final sorted = [...all.where((a) => user.badgeIds.contains(a.id)), ...all.where((a) => !user.badgeIds.contains(a.id))];
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                  children: [
                    Constrained(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('${user.badgeIds.length} of ${all.length} earned', style: context.text.bodyLarge),
                          const SizedBox(height: 14),
                          for (final a in sorted) Padding(padding: const EdgeInsets.only(bottom: 10), child: AchievementTile(a, user: user, progress: progress, unlockedAt: dates[a.id])),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

class AchievementTile extends StatelessWidget {
  const AchievementTile(this.achievement, {super.key, required this.user, required this.progress, this.unlockedAt});
  final Achievement achievement;
  final AppUser user;
  final Progress progress;
  final DateTime? unlockedAt;

  @override
  Widget build(BuildContext context) {
    final earned = user.badgeIds.contains(achievement.id);
    final current = achievement.current(user, progress).clamp(0, achievement.threshold);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Container(
              width: 52, height: 52,
              decoration: BoxDecoration(shape: BoxShape.circle, color: earned ? Brand.saffron : context.colors.surfaceContainer),
              child: Icon(earned ? achievementIcon(achievement.icon) : Icons.lock_outline, color: earned ? Brand.ink : context.colors.onSurfaceVariant),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(achievement.title, style: context.text.titleSmall),
                  Text(achievement.description, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
                  const SizedBox(height: 6),
                  if (earned)
                    Text(unlockedAt == null ? 'Earned' : 'Earned ${timeAgo(unlockedAt!)}', style: context.text.labelMedium?.copyWith(color: context.app.good))
                  else
                    Row(
                      children: [
                        Expanded(child: ProgressBar(current / achievement.threshold, height: 7, color: Brand.saffron, label: 'Progress')),
                        const SizedBox(width: 10),
                        Text('$current/${achievement.threshold}', style: context.text.labelMedium),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The locked badge the player is closest to earning.
class NextBadge extends ConsumerWidget {
  const NextBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider).valueOrNull;
    final progress = ref.watch(progressProvider).valueOrNull ?? const Progress();
    final all = ref.watch(achievementsProvider).valueOrNull;
    if (user == null || all == null) return const SizedBox(height: 90);
    double done(Achievement a) => a.current(user, progress) / a.threshold;
    final locked = all.where((a) => !user.badgeIds.contains(a.id)).toList()..sort((a, b) => done(b).compareTo(done(a)));
    if (locked.isEmpty) return const Text('You have earned every badge.');
    return AchievementTile(locked.first, user: user, progress: progress);
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../domain/models.dart';
import 'theme.dart';
import 'widgets.dart';

Category categoryOf(WidgetRef ref, String? id) =>
    ref.watch(categoriesProvider).valueOrNull?.where((c) => c.id == id).firstOrNull ?? Category(id: id ?? '', name: 'Mixed subjects');

class CategoryBadge extends StatelessWidget {
  const CategoryBadge(this.category, {super.key, this.size = 44});
  final Category category;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size, height: size,
    decoration: BoxDecoration(color: parseHex(category.color), borderRadius: BorderRadius.circular(size * 0.28)),
    child: Icon(categoryIcon(category.icon), color: Colors.white, size: size * 0.55),
  );
}

/// One quiz in a list: subject, title, length, difficulty and best score.
class QuizTile extends ConsumerWidget {
  const QuizTile(this.quiz, {super.key, this.reason, this.onTap});
  final Quiz quiz;
  final String? reason;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = categoryOf(ref, quiz.categoryId);
    final best = ref.watch(progressProvider).valueOrNull?.bestByQuiz[quiz.id];
    return TapCard(
      onTap: onTap ?? () => context.push('/quiz/${quiz.id}'),
      semanticLabel: '${quiz.title}, ${category.name}, ${quiz.difficulty.label}, ${quiz.length} questions${best == null ? '' : ', best score $best percent'}${reason == null ? '' : '. $reason'}',
      child: Row(
        children: [
          CategoryBadge(category),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(quiz.title, style: context.text.titleMedium),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DifficultyTag(quiz.difficulty),
                    Text('${quiz.length} questions, ${quiz.minutes} min', style: context.text.labelMedium?.copyWith(color: context.colors.onSurfaceVariant)),
                  ],
                ),
                if (reason != null) ...[
                  const SizedBox(height: 6),
                  Text(reason!, style: context.text.bodySmall?.copyWith(color: context.colors.primary)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (best != null)
            Column(
              children: [
                Text('$best%', style: context.text.titleMedium?.copyWith(color: best >= 80 ? context.app.good : null)),
                Text('best', style: context.text.labelSmall),
              ],
            )
          else
            Icon(Icons.chevron_right, color: context.colors.onSurfaceVariant),
        ],
      ),
    );
  }
}

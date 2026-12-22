import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';

class QuizDetailScreen extends ConsumerWidget {
  const QuizDetailScreen(this.quizId, {super.key});
  final String quizId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final relaxed = ref.watch(relaxedTimingProvider);
    final guest = ref.watch(userProvider).valueOrNull?.isGuest ?? true;
    return Scaffold(
      appBar: AppBar(),
      body: AsyncView(
        ref.watch(quizzesProvider),
        onRetry: () => ref.invalidate(quizzesProvider),
        builder: (quizzes) {
          final quiz = quizzes.where((q) => q.id == quizId).firstOrNull;
          if (quiz == null) return const Message(icon: Icons.search_off, title: 'This quiz is no longer available');
          final category = categoryOf(ref, quiz.categoryId);
          final best = ref.watch(progressProvider).valueOrNull?.bestByQuiz[quiz.id];
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
            child: Constrained(
              maxWidth: 520,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(alignment: Alignment.centerLeft, child: CategoryBadge(category, size: 72)),
                  const SizedBox(height: 18),
                  Text(quiz.title, style: context.text.headlineMedium),
                  const SizedBox(height: 4),
                  Text(category.name, style: context.text.bodyLarge?.copyWith(color: context.colors.onSurfaceVariant)),
                  if (quiz.description.isNotEmpty) ...[const SizedBox(height: 12), Text(quiz.description, style: context.text.bodyLarge)],
                  const SizedBox(height: 22),
                  _Row('Difficulty', DifficultyTag(quiz.difficulty)),
                  _Row('Questions', Text('${quiz.length}')),
                  _Row('Time for each', Text('${quiz.secondsPerQuestion * (relaxed ? 3 : 1)} seconds')),
                  if (best != null) _Row('Your best', Text('$best%')),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero, value: relaxed, onChanged: ref.read(relaxedTimingProvider.notifier).set,
                    title: const Text('Relaxed timing'), subtitle: const Text('Three times longer, without the speed bonus'),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(onPressed: () => context.push('/play/quiz/${quiz.id}'), child: Text(best == null ? 'Start quiz' : 'Play again')),
                  const SizedBox(height: 10),
                  AsyncButton(
                    label: 'Challenge friends', icon: Icons.groups_outlined, outlined: true,
                    onPressed: () async {
                      if (guest) {
                        context.push('/sign-up');
                        return;
                      }
                      final room = await ref.read(backendProvider).call('createRoom', {'quizId': quiz.id});
                      if (context.mounted) context.push('/rooms/${room['code']}');
                    },
                  ),
                  if (best != null) ...[
                    const SizedBox(height: 14),
                    Text('Repeats earn a quarter of the XP.', textAlign: TextAlign.center, style: context.text.bodySmall),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value);
  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 13),
    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.colors.outlineVariant))),
    child: Row(children: [Expanded(child: Text(label, style: context.text.bodyLarge)), DefaultTextStyle.merge(style: context.text.titleSmall, child: value)]),
  );
}

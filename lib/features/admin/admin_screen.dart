import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/admin.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../quiz/result_screen.dart' show timeAgo;
import 'admin_editors.dart';

/// The rules and functions check the admin claim on every request. Hiding this
/// screen from other players is only a courtesy.
class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(isAdminProvider);
    if (admin.valueOrNull != true) {
      return Scaffold(appBar: AppBar(), body: admin.isLoading ? const Center(child: BrandLoader()) : const Message(icon: Icons.lock_outline, title: 'Admins only', body: 'This account does not have admin access.'));
    }
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin dashboard'),
          bottom: const TabBar(isScrollable: true, tabs: [Tab(text: 'Overview'), Tab(text: 'Quizzes'), Tab(text: 'Categories'), Tab(text: 'Reports'), Tab(text: 'Players')]),
        ),
        body: const TabBarView(children: [_Overview(), _Quizzes(), _Categories(), _Reports(), _Players()]),
      ),
    );
  }
}

void _open(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

class _Page extends StatelessWidget {
  const _Page(this.children);
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
    children: [Constrained(maxWidth: 860, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))],
  );
}

class _Overview extends ConsumerWidget {
  const _Overview();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page([
    AsyncView(
      ref.watch(adminCountsProvider), onRetry: () => ref.invalidate(adminCountsProvider), loadingHeight: 160,
      builder: (counts) => Wrap(
        spacing: 36, runSpacing: 20,
        children: [for (final MapEntry(:key, :value) in counts.entries) SizedBox(width: 130, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('$value', style: context.text.headlineMedium), Text(key, style: context.text.bodySmall)]))],
      ),
    ),
    const SizedBox(height: 22),
    Wrap(
      spacing: 10, runSpacing: 10,
      children: [
        OutlinedButton.icon(icon: const Icon(Icons.campaign_outlined), label: const Text('Send an announcement'), onPressed: () => _open(context, const AnnouncementEditor())),
        OutlinedButton.icon(icon: const Icon(Icons.admin_panel_settings_outlined), label: const Text('Manage admins'), onPressed: () => _open(context, const AdminRoleEditor())),
      ],
    ),
    const SectionTitle('Latest activity'),
    _Results(ref.watch(adminResultsProvider(null))),
  ]);
}

class _Results extends StatelessWidget {
  const _Results(this.value);
  final AsyncValue<List<QuizResult>> value;

  @override
  Widget build(BuildContext context) => AsyncView(
    value,
    builder: (list) => list.isEmpty
        ? const Text('No quizzes finished yet.')
        : Column(
            children: [
              for (final r in list)
                ListTile(
                  contentPadding: EdgeInsets.zero, title: Text('${r.username}: ${r.title}'),
                  subtitle: Text('${r.correct} of ${r.total} right${r.createdAt == null ? '' : ', ${timeAgo(r.createdAt!)}'}'), trailing: Text('${r.percent}%', style: context.text.titleMedium),
                ),
            ],
          ),
  );
}

class _Quizzes extends ConsumerWidget {
  const _Quizzes();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page([
    Align(alignment: Alignment.centerLeft, child: FilledButton.icon(icon: const Icon(Icons.add), label: const Text('New quiz'), onPressed: () => _open(context, const QuizEditor()))),
    const SizedBox(height: 12),
    AsyncView(ref.watch(adminQuizzesProvider), builder: (list) => list.isEmpty ? const Text('No quizzes yet.') : Column(children: [for (final q in list) _QuizRow(q)])),
  ]);
}

class _QuizRow extends ConsumerWidget {
  const _QuizRow(this.quiz);
  final Quiz quiz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(quizPerformanceProvider(quiz.id));
    final performance = stats.when(
      data: (p) => p.plays == 0 ? 'Not played yet' : 'Played ${p.plays} times, average ${p.average?.round() ?? 0}%',
      loading: () => '', error: (_, _) => 'Statistics unavailable',
    );
    return ListTile(
      contentPadding: EdgeInsets.zero, leading: CategoryBadge(categoryOf(ref, quiz.categoryId), size: 40), title: Text(quiz.title),
      subtitle: Text('${quiz.difficulty.label}, ${quiz.questionCount} questions\n$performance'), isThreeLine: true,
      trailing: quiz.published ? const Icon(Icons.chevron_right) : const Text('Draft'), onTap: () => _open(context, QuizManager(quiz.id)),
    );
  }
}

/// One quiz: its settings and its questions.
class QuizManager extends ConsumerWidget {
  const QuizManager(this.quizId, {super.key});
  final String quizId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quiz = ref.watch(adminQuizzesProvider).valueOrNull?.where((q) => q.id == quizId).firstOrNull;
    if (quiz == null) return Scaffold(appBar: AppBar(), body: const Message(icon: Icons.search_off, title: 'This quiz is not available'));
    return Scaffold(
      appBar: AppBar(
        title: Text(quiz.title),
        actions: [
          IconButton(tooltip: 'Edit quiz', icon: const Icon(Icons.edit_outlined), onPressed: () => _open(context, QuizEditor(quiz: quiz))),
          IconButton(
            tooltip: 'Delete quiz', icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              if (!await confirm(context, title: 'Delete "${quiz.title}"?', body: 'Its ${quiz.questionCount} questions are deleted too. Past results stay.', action: 'Delete quiz', danger: true)) return;
              try {
                await ref.read(adminProvider).deleteQuiz(quiz.id);
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) showMessage(context, friendlyError(e));
              }
            },
          ),
        ],
      ),
      body: _Page([
        Text(quiz.published ? 'Published. Players get ${quiz.length} of ${quiz.questionCount} questions, ${quiz.secondsPerQuestion} seconds each.' : 'Draft. Players cannot see this quiz yet.'),
        const SizedBox(height: 14),
        Align(alignment: Alignment.centerLeft, child: FilledButton.icon(icon: const Icon(Icons.add), label: const Text('Add question'), onPressed: () => _open(context, QuestionEditor(quiz: quiz)))),
        const SizedBox(height: 8),
        AsyncView(
          ref.watch(adminQuestionsProvider(quiz.id)),
          builder: (list) => list.isEmpty
              ? const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Text('Add at least one question before publishing.'))
              : Column(
                  children: [
                    for (final q in list)
                      ListTile(
                        contentPadding: EdgeInsets.zero, title: Text(q.question.text),
                        subtitle: Text('Answer: ${q.question.options.where((o) => o.id == q.correctOptionId).firstOrNull?.text ?? 'missing'}'),
                        leading: Icon(switch (q.question.type) { 'image' => Icons.image_outlined, 'true_false' => Icons.rule, _ => Icons.list_alt }),
                        trailing: IconButton(
                          tooltip: 'Delete question', icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, title: 'Delete this question?', body: q.question.text, action: 'Delete question', danger: true)) return;
                            try {
                              await ref.read(adminProvider).deleteQuestion(q.id);
                            } catch (e) {
                              if (context.mounted) showMessage(context, friendlyError(e));
                            }
                          },
                        ),
                        onTap: () => _open(context, QuestionEditor(quiz: quiz, existing: q)),
                      ),
                  ],
                ),
        ),
      ]),
    );
  }
}

class _Categories extends ConsumerWidget {
  const _Categories();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page([
    Align(alignment: Alignment.centerLeft, child: FilledButton.icon(icon: const Icon(Icons.add), label: const Text('New category'), onPressed: () => _open(context, const CategoryEditor()))),
    const SizedBox(height: 12),
    AsyncView(
      ref.watch(categoriesProvider),
      builder: (list) => Column(
        children: [
          for (final c in list)
            ListTile(contentPadding: EdgeInsets.zero, leading: CategoryBadge(c, size: 40), title: Text(c.name), subtitle: Text(c.description), trailing: const Icon(Icons.chevron_right), onTap: () => _open(context, CategoryEditor(category: c))),
        ],
      ),
    ),
  ]);
}

class _Reports extends ConsumerWidget {
  const _Reports();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> close(Report r, String status) async {
      try {
        await ref.read(adminProvider).setReportStatus(r.id, status);
        ref.invalidate(adminCountsProvider);
      } catch (e) {
        if (context.mounted) showMessage(context, friendlyError(e));
      }
    }

    return _Page([
      AsyncView(
        ref.watch(adminReportsProvider),
        builder: (list) => list.isEmpty
            ? const Message(icon: Icons.check_circle_outline, title: 'No open reports')
            : Column(
                children: [
                  for (final r in list)
                    Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r.questionText, style: context.text.titleMedium),
                            const SizedBox(height: 6),
                            Text(r.reason),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(onPressed: () => _open(context, QuizManager(r.quizId)), child: const Text('Open quiz')),
                                TextButton(onPressed: () => close(r, 'resolved'), child: const Text('Mark fixed')),
                                TextButton(onPressed: () => close(r, 'dismissed'), child: const Text('Dismiss')),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    ]);
  }
}

class _Players extends ConsumerWidget {
  const _Players();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Page([
    AsyncView(
      ref.watch(adminUsersProvider),
      builder: (list) => Column(
        children: [
          for (final u in list)
            ListTile(
              contentPadding: EdgeInsets.zero, leading: Avatar(name: u.username, url: u.photoUrl, size: 40), title: Text(u.username),
              subtitle: Text('Level ${u.level}, ${u.stat('quizzesCompleted')} quizzes${u.lastActiveDate == null ? '' : ', last active ${u.lastActiveDate}'}'), trailing: Text('${u.xp} XP'),
              onTap: () => _open(context, _PlayerActivity(u)),
            ),
        ],
      ),
    ),
  ]);
}

class _PlayerActivity extends ConsumerWidget {
  const _PlayerActivity(this.user);
  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(user.username)),
    body: _Page([
      Text('${user.isGuest ? 'Guest' : 'Registered'}, level ${user.level}, ${user.xp} XP', style: context.text.bodyLarge),
      Text('${user.stat('correctAnswers')} of ${user.stat('questionsAnswered')} answers right'),
      const SectionTitle('Finished quizzes'),
      _Results(ref.watch(adminResultsProvider(user.uid))),
    ]),
  );
}

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/levels.dart';
import '../../domain/models.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';
import 'quiz_screen.dart';

const _xpLabels = {'answers': 'Correct answers', 'completion': 'Finished the quiz', 'highScore': 'Scored 80% or more', 'perfect': 'Perfect score', 'daily': 'Daily challenge bonus', 'streak': 'Daily streak'};

class ResultScreen extends ConsumerStatefulWidget {
  const ResultScreen(this.resultId, {super.key, this.unlocked = const []});
  final String resultId;
  final List<Achievement> unlocked;

  @override
  ConsumerState<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends ConsumerState<ResultScreen> {
  final _confetti = ConfettiController(duration: const Duration(seconds: 2));
  bool _announced = false;

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  String _summary(QuizResult r, bool arabic) {
    final badges = widget.unlocked.map((a) => a.title).join(', ');
    return arabic
        ? 'أجبت عن ${r.correct} من ${r.total} إجابة صحيحة، وكسبت ${r.xp} نقطة خبرة. ${badges.isEmpty ? '' : 'إنجاز جديد: $badges.'}'
        : 'You got ${r.correct} of ${r.total} right and earned ${r.xp} XP. ${badges.isEmpty ? '' : 'Achievement unlocked: $badges.'}';
  }

  void _announce(QuizResult r) {
    if (_announced) return;
    _announced = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (r.percent == 100 && !reduceMotion(context)) _confetti.play();
      final voice = ref.read(voiceProvider);
      if (voice.active) voice.speak(_summary(r, voice.arabic));
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(resultProvider(widget.resultId));
    return VoiceScope(
      surface: VoiceSurface(describe: (ar) => result.valueOrNull == null ? '' : _summary(result.value!, ar)),
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => context.canPop() ? context.pop() : context.go('/home')),
          actions: const [VoiceButton(compact: true), SizedBox(width: 8)],
        ),
        bottomNavigationBar: const VoiceBar(),
        body: Stack(
          alignment: Alignment.topCenter,
          children: [
            AsyncView(
              result,
              onRetry: () => ref.invalidate(resultProvider(widget.resultId)),
              builder: (r) {
                if (r == null) return const Message(icon: Icons.search_off, title: 'Result not found');
                _announce(r);
                return _content(context, r);
              },
            ),
            ConfettiWidget(confettiController: _confetti, blastDirectionality: BlastDirectionality.explosive, numberOfParticles: 24, gravity: 0.25, colors: const [Brand.saffron, Brand.teal, Color(0xFFF2553D), Color(0xFF7ED4CF)]),
          ],
        ),
      ),
    );
  }

  Widget _content(BuildContext context, QuizResult r) {
    final headline = switch (r.percent) { 100 => 'Perfect score!', >= 80 => 'Great work', >= 50 => 'Good effort', _ => 'Keep practising' };
    final seconds = (r.durationMs / 1000).round();
    final levelUp = r.level > r.levelBefore;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      child: Constrained(
        maxWidth: 600,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: ScoreRing(
                value: r.percent / 100, size: 176, color: r.percent >= 50 ? Brand.saffron : context.colors.error,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedCount(r.percent, suffix: '%', style: context.text.displaySmall),
                    Text('${r.correct} of ${r.total} right', style: context.text.bodyMedium),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(headline, textAlign: TextAlign.center, style: context.text.headlineMedium),
            const SizedBox(height: 4),
            Text('${r.title}, finished in ${seconds >= 60 ? '${seconds ~/ 60} min ' : ''}${seconds % 60} s', textAlign: TextAlign.center, style: context.text.bodyMedium?.copyWith(color: context.colors.onSurfaceVariant)),
            for (final a in widget.unlocked) _Unlocked(a),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [Expanded(child: Text('XP earned', style: context.text.titleMedium)), AnimatedCount(r.xp, prefix: '+', style: context.text.headlineSmall?.copyWith(color: context.app.reward))]),
                    const SizedBox(height: 8),
                    for (final part in r.xpParts.entries.where((e) => e.value > 0))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [Expanded(child: Text(_xpLabels[part.key] ?? part.key, style: context.text.bodyMedium)), Text('+${part.value}', style: context.text.bodyMedium)]),
                      ),
                    if (r.isReplay && r.mode == 'quiz') Text('You have finished this quiz before, so it earns a quarter of the XP.', style: context.text.bodySmall),
                    if (r.xp == 0) Text('Get at least one answer right to earn XP.', style: context.text.bodySmall),
                    const Divider(height: 26),
                    Text(levelUp ? 'You reached level ${r.level}: ${levelTitle(r.level)}' : 'Level ${r.level}, ${r.streak}-day streak', style: context.text.titleSmall?.copyWith(color: levelUp ? context.app.reward : null)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (r.mode == 'room')
              FilledButton(onPressed: () => context.pushReplacement('/rooms/${r.roomCode}'), child: const Text('See the room result'))
            else if (r.mode == 'quiz')
              FilledButton(onPressed: () => context.pushReplacement('/play/quiz/${r.quizId}'), child: const Text('Play again')),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => context.go('/home'), child: const Text('Back to home')),
            const SectionTitle('Review your answers'),
            for (final (i, item) in r.review.indexed) _ReviewTile(i + 1, item, r),
          ],
        ),
      ),
    );
  }
}

class _Unlocked extends StatelessWidget {
  const _Unlocked(this.achievement);
  final Achievement achievement;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: reduceMotion(context) ? 1 : 0.6, end: 1),
    duration: const Duration(milliseconds: 700),
    curve: Curves.elasticOut,
    builder: (_, v, child) => Transform.scale(scale: v, child: child),
    child: Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Brand.saffron, borderRadius: BorderRadius.circular(18)),
      child: Row(
        children: [
          Icon(achievementIcon(achievement.icon), color: Brand.ink, size: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Badge unlocked: ${achievement.title}', style: context.text.titleMedium?.copyWith(color: Brand.ink)),
                Text(achievement.description, style: context.text.bodyMedium?.copyWith(color: Brand.ink)),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReviewTile extends ConsumerWidget {
  const _ReviewTile(this.number, this.item, this.result);
  final int number;
  final ReviewItem item;
  final QuizResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = item.question, v = item.verdict;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: ExpansionTile(
          shape: const Border(),
          leading: Icon(v.isCorrect ? Icons.check_circle : Icons.cancel, color: v.isCorrect ? context.app.good : context.app.bad, semanticLabel: v.isCorrect ? 'Correct' : 'Incorrect'),
          title: Text('$number. ${q.text}', style: context.text.titleSmall),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final o in q.options)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: OptionTile(text: o.text, status: optionStatus(o.id, selected: v.optionId, verdict: v))),
            if (v.timedOut) Text('You ran out of time on this one.', style: context.text.bodyMedium),
            if (v.explanation.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(v.explanation, style: context.text.bodyLarge)),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(icon: const Icon(Icons.auto_awesome_outlined), label: const Text('Ask the coach'), onPressed: () => context.push('/coach?result=${result.id}&question=${q.id}', extra: q.text)),
                TextButton.icon(icon: const Icon(Icons.flag_outlined), label: const Text('Report'), onPressed: () => _report(context, ref)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _report(BuildContext context, WidgetRef ref) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('What is wrong?'),
        children: [
          for (final r in const ['The marked answer is wrong', 'The question is unclear', 'There is a typing mistake', 'It is offensive or unsuitable'])
            SimpleDialogOption(padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14), onPressed: () => Navigator.pop(c, r), child: Text(r)),
        ],
      ),
    );
    if (reason == null) return;
    await ref.read(profileServiceProvider).report(uid: result.uid, quizId: result.quizId, question: item.question, reason: reason);
    if (context.mounted) showMessage(context, 'Thank you. Our team will take a look.');
  }
}

/// A past result in a list.
class ResultTile extends ConsumerWidget {
  const ResultTile(this.result, {super.key});
  final QuizResult result;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    onTap: () => context.push('/result/${result.id}'),
    leading: result.categoryId == null ? const _DailyBadge() : CategoryBadge(categoryOf(ref, result.categoryId)),
    title: Text(result.title),
    subtitle: Text('${result.correct} of ${result.total} right${result.createdAt == null ? '' : ', ${timeAgo(result.createdAt!)}'}'),
    trailing: Text('+${result.xp} XP', style: context.text.titleSmall?.copyWith(color: context.app.reward)),
  );
}

class _DailyBadge extends StatelessWidget {
  const _DailyBadge();

  @override
  Widget build(BuildContext context) => Container(
    width: 44, height: 44, decoration: BoxDecoration(color: Brand.saffron, borderRadius: BorderRadius.circular(12)),
    child: const Icon(Icons.bolt, color: Brand.ink),
  );
}

String timeAgo(DateTime time) {
  final d = DateTime.now().difference(time);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  if (d.inDays < 30) return '${d.inDays} days ago';
  return '${time.year}-${time.month.toString().padLeft(2, '0')}-${time.day.toString().padLeft(2, '0')}';
}

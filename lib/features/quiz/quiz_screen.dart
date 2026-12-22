import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/backend.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/voice_commands.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';
import 'quiz_controller.dart';

class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen(this.launch, {super.key});
  final QuizLaunch launch;

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> with SingleTickerProviderStateMixin {
  // Real time, so it must not speed up when the device has animations turned off.
  late final _clock = AnimationController(vsync: this, animationBehavior: AnimationBehavior.preserve)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) ref.read(_provider.notifier).answer(null);
    });
  final _scroll = ScrollController();
  bool _leaving = false;

  AutoDisposeStateNotifierProvider<QuizController, QuizState> get _provider => quizControllerProvider(widget.launch);

  @override
  void dispose() {
    _clock.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChange(QuizState? before, QuizState now) {
    if (now.finished != null) {
      final f = now.finished!;
      _leaving = true;
      context.pushReplacement('/result/${f.resultId}', extra: f.unlocked);
      return;
    }
    final questionChanged = now.question != null && (before?.question?.id != now.question!.id);
    if (questionChanged) {
      _startClock(now);
      if (_scroll.hasClients) _scroll.jumpTo(0);
      final voice = ref.read(voiceProvider);
      if (voice.active) voice.speak(_readQuestion(now, voice.arabic), thenListen: true);
    }
    if (now.submitting && !(before?.submitting ?? false)) _clock.stop();
    if (now.verdict != null && before?.verdict == null) {
      now.verdict!.isCorrect ? HapticFeedback.lightImpact() : HapticFeedback.mediumImpact();
      final voice = ref.read(voiceProvider);
      if (voice.active) voice.speak(_readVerdict(now, voice.arabic), thenListen: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      });
    }
  }

  void _startClock(QuizState s) {
    final full = s.session!.secondsPerQuestion * 1000;
    _clock.duration = Duration(milliseconds: full);
    _clock.forward(from: (1 - s.limitMs / full).clamp(0.0, 1.0));
  }

  String _readQuestion(QuizState s, bool arabic) {
    final q = s.question!;
    final options = q.type == 'true_false'
        ? (arabic ? 'صح أم خطأ؟' : 'True or false?')
        : [for (final (i, o) in q.options.indexed) '${'ABCDEF'[i]}: ${o.text}'].join('. ');
    return '${arabic ? 'السؤال' : 'Question'} ${s.index + 1}. ${q.text} $options';
  }

  String _readVerdict(QuizState s, bool arabic) {
    final v = s.verdict!;
    final right = s.question!.options.firstWhere((o) => o.id == v.correctOptionId).text;
    final ruling = v.isCorrect
        ? (arabic ? 'إجابة صحيحة!' : 'Correct!')
        : '${v.timedOut ? (arabic ? 'انتهى الوقت.' : 'Time is up.') : (arabic ? 'إجابة غير صحيحة.' : 'Not quite.')} ${arabic ? 'الإجابة هي' : 'The answer is'} $right.';
    return '$ruling ${v.explanation} ${arabic ? 'قل التالي للمتابعة.' : 'Say next to continue.'}';
  }

  bool _onSpeech(String heard, VoiceCommand command) {
    final s = ref.read(_provider);
    final voice = ref.read(voiceProvider);
    final controller = ref.read(_provider.notifier);
    if (s.verdict != null && command.intent == VoiceIntent.next) {
      controller.next();
      return true;
    }
    if (s.canAnswer) {
      final option = matchAnswer(heard, s.question!.options);
      if (option != null) {
        controller.answer(option.id);
        return true;
      }
    }
    if (command.intent == VoiceIntent.back) {
      _confirmLeave();
      return true;
    }
    // Reading and help work as usual; anything else must not leave the quiz by accident.
    if (command.intent == VoiceIntent.read || command.intent == VoiceIntent.help) return false;
    voice.speak(
      s.canAnswer
          ? voice.say('I did not catch an answer. Say A, B, C or the answer itself.', 'لم أفهم الإجابة. قل ألف أو باء أو جيم، أو قل الإجابة نفسها.')
          : voice.say('Say next to continue.', 'قل التالي للمتابعة.'),
      thenListen: true,
    );
    return true;
  }

  Future<void> _confirmLeave() async {
    final room = widget.launch.mode == 'room';
    final leave = await confirm(
      context, title: 'Leave this quiz?', action: 'Leave', cancel: 'Keep playing',
      body: room ? 'The game goes on without you, and your score stays as it is.' : 'You can come back to it within 24 hours. The clock on this question keeps running.',
    );
    if (!leave || !mounted) return;
    if (room) ref.read(backendProvider).call('leaveRoom', {'code': widget.launch.roomCode}).ignore();
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.canPop() ? context.pop() : context.go('/home');
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_provider, _onChange);
    final s = ref.watch(_provider);
    final session = s.session;
    return PopScope(
      canPop: _leaving || session == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _confirmLeave();
      },
      child: VoiceScope(
        surface: VoiceSurface(
          hints: const ['A', 'B', 'next', 'repeat'],
          describe: (ar) => s.question == null ? '' : s.verdict == null ? _readQuestion(s, ar) : _readVerdict(s, ar),
          onSpeech: _onSpeech,
        ),
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(tooltip: 'Leave quiz', icon: const Icon(Icons.close), onPressed: () => Navigator.maybePop(context)),
            title: Text(session?.title ?? ''),
            actions: [
              const VoiceButton(compact: true),
              Padding(
                padding: const EdgeInsets.only(right: 16, left: 4),
                child: Semantics(
                  label: '${s.points} points', excludeSemantics: true,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                    child: Text('${s.points}', key: ValueKey(s.points), style: context.text.titleLarge?.copyWith(color: context.colors.primary)),
                  ),
                ),
              ),
            ],
          ),
          body: SafeArea(child: _body(context, s)),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, QuizState s) {
    final q = s.question;
    if (q == null) {
      return s.error != null
          ? Message(icon: Icons.quiz_outlined, title: 'This quiz could not start', body: s.error, action: 'Try again', onAction: ref.read(_provider.notifier).retry)
          : const Center(child: BrandLoader());
    }
    final total = s.session!.questions.length;
    final feedback = s.verdict;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Constrained(child: Column(children: [ProgressBar((s.index + (feedback == null ? 0 : 1)) / total, height: 6, label: 'Quiz progress'), const SizedBox(height: 12), _TimerRow(clock: _clock, label: 'Question ${s.index + 1} of $total')])),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Constrained(
              child: AnimatedSwitcher(
                duration: reduceMotion(context) ? Duration.zero : const Duration(milliseconds: 280),
                transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.08, 0), end: Offset.zero).animate(a), child: child)),
                layoutBuilder: (current, _) => current ?? const SizedBox.shrink(),
                child: Column(
                  key: ValueKey(q.id),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (q.imageUrl != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.network(
                          q.imageUrl!, height: 190, fit: BoxFit.contain, semanticLabel: 'Picture for this question',
                          loadingBuilder: (_, child, p) => p == null ? child : const SizedBox(height: 190, child: Center(child: BrandLoader(size: 40))),
                          errorBuilder: (_, _, _) => const SizedBox(height: 120, child: Message(icon: Icons.broken_image_outlined, title: 'The picture did not load')),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(q.text, style: context.text.headlineSmall),
                    const SizedBox(height: 20),
                    for (final (i, o) in q.options.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: OptionTile(
                          letter: q.type == 'true_false' ? null : 'ABCDEF'[i], text: o.text,
                          status: optionStatus(o.id, selected: s.selectedId, verdict: feedback),
                          onTap: s.canAnswer ? () => ref.read(_provider.notifier).answer(o.id) : null,
                        ),
                      ),
                    if (feedback != null) FeedbackPanel(verdict: feedback),
                  ],
                ),
              ),
            ),
          ),
        ),
        const VoiceBar(),
        if (s.error != null)
          _BottomBar(child: Row(children: [Expanded(child: Text(s.error!)), const SizedBox(width: 12), FilledButton(onPressed: ref.read(_provider.notifier).retry, child: const Text('Try again'))]))
        else if (feedback != null)
          _BottomBar(
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: s.submitting ? null : ref.read(_provider.notifier).next,
                child: s.submitting ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(s.isLast ? 'See my score' : 'Next question'),
              ),
            ),
          ),
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 16), child: Constrained(child: child));
}

class _TimerRow extends StatelessWidget {
  const _TimerRow({required this.clock, required this.label});
  final AnimationController clock;
  final String label;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) {
      final left = 1 - clock.value;
      final seconds = ((clock.duration?.inMilliseconds ?? 0) * left / 1000).ceil();
      final urgent = seconds <= 5;
      final color = urgent ? context.colors.error : context.colors.onSurface;
      return Row(
        children: [
          Expanded(child: Text(label, style: context.text.labelLarge?.copyWith(color: context.colors.onSurfaceVariant))),
          Icon(Icons.timer_outlined, size: 20, color: color),
          const SizedBox(width: 5),
          Text('$seconds', semanticsLabel: '$seconds seconds left', style: context.text.titleMedium?.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      );
    },
  );
}

enum OptionStatus { idle, waiting, correct, wrong, dimmed }

OptionStatus optionStatus(String id, {String? selected, Verdict? verdict}) {
  if (verdict == null) return selected == id ? OptionStatus.waiting : OptionStatus.idle;
  if (id == verdict.correctOptionId) return OptionStatus.correct;
  return id == selected ? OptionStatus.wrong : OptionStatus.dimmed;
}

class OptionTile extends StatelessWidget {
  const OptionTile({super.key, this.letter, required this.text, required this.status, this.onTap});
  final String? letter;
  final String text;
  final OptionStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, app = context.app;
    // Icons repeat the meaning of the colours.
    final (fill, line, ink, icon, spoken) = switch (status) {
      OptionStatus.idle => (c.surfaceContainerLowest, c.outlineVariant, c.onSurface, null, ''),
      OptionStatus.waiting => (c.surfaceContainerLow, c.primary, c.onSurface, null, ', selected'),
      OptionStatus.correct => (app.goodSoft, app.good, app.good, Icons.check_circle, ', correct answer'),
      OptionStatus.wrong => (app.badSoft, app.bad, app.bad, Icons.cancel, ', your answer, incorrect'),
      OptionStatus.dimmed => (c.surfaceContainerLowest, c.outlineVariant, c.onSurfaceVariant, null, ''),
    };
    return Semantics(
      button: true, enabled: onTap != null, label: '${letter == null ? '' : '$letter, '}$text$spoken', excludeSemantics: true, onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(color: fill, border: Border.all(color: line, width: status == OptionStatus.idle || status == OptionStatus.dimmed ? 1.2 : 2), borderRadius: BorderRadius.circular(16)),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16), onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Row(
                children: [
                  if (letter != null) ...[Text(letter!, style: context.text.titleMedium?.copyWith(color: ink.withValues(alpha: 0.75))), const SizedBox(width: 14)],
                  Expanded(child: Text(text, style: context.text.titleMedium?.copyWith(color: ink))),
                  if (status == OptionStatus.waiting) const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  if (icon != null) Icon(icon, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FeedbackPanel extends StatelessWidget {
  const FeedbackPanel({super.key, required this.verdict});
  final Verdict verdict;

  @override
  Widget build(BuildContext context) {
    final good = verdict.isCorrect;
    final ink = good ? context.app.good : context.app.bad;
    return Semantics(
      liveRegion: true,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
        builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 14 * (1 - v)), child: child)),
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(good ? 'Correct, +${verdict.points} points' : verdict.timedOut ? 'Time ran out' : 'Not quite', style: context.text.titleLarge?.copyWith(color: ink)),
              if (verdict.explanation.isNotEmpty) ...[const SizedBox(height: 6), Text(verdict.explanation, style: context.text.bodyLarge)],
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/quiz_widgets.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../../data/providers.dart';
import '../../domain/coach_match.dart';
import '../../domain/models.dart';
import '../voice/voice_controller.dart';
import '../voice/voice_widgets.dart';

class _Turn {
  const _Turn(this.mine, this.text, [this.quizIds = const [], this.sent = true]);
  final bool mine;
  final String text;
  final List<String> quizIds;

  /// False for guide text that is not part of the AI conversation.
  final bool sent;
}

/// Two helpers in one place: a guided chooser that always works, matching real
/// quizzes to the answers given, and an AI chat for everything else.
class CoachScreen extends ConsumerStatefulWidget {
  const CoachScreen({super.key, this.resultId, this.questionId, this.questionText});
  final String? resultId, questionId, questionText;

  @override
  ConsumerState<CoachScreen> createState() => _CoachScreenState();
}

class _CoachScreenState extends ConsumerState<CoachScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  bool _busy = false;
  String? _error;

  // Guided chooser. A null step means it is finished or not in use.
  int? _step;
  String? _subject;
  Difficulty? _level;
  bool _challenge = false;

  bool get _explaining => widget.resultId != null;

  @override
  void initState() {
    super.initState();
    if (_explaining) {
      _turns.add(_Turn(false, 'You asked about: ${widget.questionText ?? 'this question'}', const [], false));
      WidgetsBinding.instance.addPostFrameCallback((_) => _send('Please explain this question and my answer.'));
    } else {
      _step = 0;
      _turns.add(const _Turn(false, 'Hi, I am Zaki. What subject do you want to learn?', [], false));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _add(_Turn turn) {
    setState(() => _turns.add(turn));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    });
    final voice = ref.read(voiceProvider);
    if (!turn.mine && voice.active) voice.speak(turn.text, thenListen: true);
  }

  Future<void> _send(String text) async {
    final message = text.trim();
    if (message.isEmpty || _busy) return;
    _input.clear();
    _step = null;
    _add(_Turn(true, message));
    await _ask();
  }

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final reply = await ref.read(backendProvider).call('aiAssistant', {
        'messages': [for (final t in _turns.where((t) => t.sent)) {'role': t.mine ? 'user' : 'assistant', 'text': t.text}],
        if (_explaining) ...{'resultId': widget.resultId, 'questionId': widget.questionId},
      });
      if (mounted) _add(_Turn(false, reply['reply'] ?? '', List<String>.from(reply['recommendedQuizIds'] ?? const [])));
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _pick(String label, VoidCallback store, String? next) {
    store();
    _add(_Turn(true, label));
    if (next != null) {
      _step = _step! + 1;
      _add(_Turn(false, next));
    }
  }

  void _finishGuide(int minutes) {
    _step = null;
    final matches = matchQuizzes(
      ref.read(quizzesProvider).valueOrNull ?? const [], progress: ref.read(progressProvider).valueOrNull ?? const Progress(),
      categoryId: _subject, level: _level!, challenge: _challenge, minutes: minutes,
    );
    _add(_Turn(false, matches.isEmpty ? 'Nothing fits that exactly. Try giving yourself more time, or another subject.' : 'These fit best. You can also ask me anything below.', [for (final q in matches) q.id]));
  }

  List<Widget> _choices() {
    ActionChip chip(String label, VoidCallback onTap) => ActionChip(label: Text(label), onPressed: () => setState(onTap));
    return switch (_step) {
      0 => [
        for (final c in ref.watch(categoriesProvider).valueOrNull ?? const <Category>[]) chip(c.name, () => _pick(c.name, () => _subject = c.id, 'What is your current knowledge level?')),
        chip('Anything', () => _pick('Anything', () => _subject = null, 'What is your current knowledge level?')),
      ],
      1 => [
        for (final (d, label) in const [(Difficulty.easy, 'Beginner'), (Difficulty.medium, 'I know the basics'), (Difficulty.hard, 'Confident')])
          chip(label, () => _pick(label, () => _level = d, 'Do you prefer easy or challenging questions?')),
      ],
      2 => [
        chip('Easy', () => _pick('Easy', () => _challenge = false, 'How much time do you have?')),
        chip('Challenging', () => _pick('Challenging', () => _challenge = true, 'How much time do you have?')),
      ],
      3 => [
        for (final (m, label) in const [(2, '2 minutes'), (5, '5 minutes'), (60, 'No rush')])
          chip(label, () {
            _pick(label, () {}, null);
            _finishGuide(m);
          }),
      ],
      _ => const [],
    };
  }

  @override
  Widget build(BuildContext context) {
    final quizzes = {for (final q in ref.watch(quizzesProvider).valueOrNull ?? const <Quiz>[]) q.id: q};
    final choices = _choices();
    return VoiceScope(
      surface: VoiceSurface(
        describe: (_) => _turns.lastWhere((t) => !t.mine).text,
        onSpeech: (heard, command) {
          // Free speech is a message to the coach; clear commands still work.
          if (command.query != heard.toLowerCase() && command.intent.name != 'unknown') return false;
          _send(heard);
          return true;
        },
      ),
      child: Scaffold(
        appBar: AppBar(title: const Text('Zaki, your coach'), actions: const [VoiceButton(compact: true), SizedBox(width: 8)]),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scroll, padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  children: [
                    Constrained(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final t in _turns) ...[
                            _Bubble(t),
                            for (final id in t.quizIds) if (quizzes[id] != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: QuizTile(quizzes[id]!)),
                          ],
                          if (_busy) const Padding(padding: EdgeInsets.all(8), child: Align(alignment: Alignment.centerLeft, child: BrandLoader(size: 32))),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(children: [Expanded(child: Semantics(liveRegion: true, child: Text(_error!, style: TextStyle(color: context.colors.error)))), TextButton(onPressed: _ask, child: const Text('Try again'))]),
                            ),
                          if (choices.isNotEmpty) Wrap(spacing: 8, runSpacing: 4, children: choices),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const VoiceBar(),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 12, 6),
                child: Constrained(
                  child: Row(
                    children: [
                      Expanded(child: TextField(controller: _input, minLines: 1, maxLines: 4, maxLength: 1000, textInputAction: TextInputAction.send, onSubmitted: _send, decoration: const InputDecoration(hintText: 'Ask about a topic or a quiz', counterText: ''))),
                      const SizedBox(width: 6),
                      IconButton.filled(tooltip: 'Send', icon: const Icon(Icons.arrow_upward), onPressed: _busy ? null : () => _send(_input.text)),
                    ],
                  ),
                ),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Zaki uses AI and can make mistakes. Your messages and quiz results are sent to it to answer you.', textAlign: TextAlign.center, style: context.text.bodySmall)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.turn);
  final _Turn turn;

  @override
  Widget build(BuildContext context) => Align(
    alignment: turn.mine ? Alignment.centerRight : Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 520), margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(color: turn.mine ? context.colors.primary : context.colors.surfaceContainer, borderRadius: BorderRadius.circular(18)),
      child: SelectableText(
        turn.text, textDirection: RegExp('[\u0600-\u06FF]').hasMatch(turn.text) ? TextDirection.rtl : TextDirection.ltr,
        style: context.text.bodyLarge?.copyWith(color: turn.mine ? context.colors.onPrimary : null),
      ),
    ),
  );
}

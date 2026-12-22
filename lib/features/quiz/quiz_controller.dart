import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors.dart';
import '../../core/firebase_bootstrap.dart';
import '../../data/backend.dart';
import '../../data/providers.dart';
import '../../domain/models.dart';

class QuizState {
  const QuizState({this.session, this.index = 0, this.limitMs = 0, this.selectedId, this.verdict, this.submitting = false, this.points = 0, this.correct = 0, this.error, this.finished});

  final QuizSession? session;
  final int index;

  /// Time available for the question on screen. Less than a full turn after a resume.
  final int limitMs;
  final String? selectedId;
  final Verdict? verdict;
  final bool submitting;
  final int points, correct;
  final String? error;
  final FinishedQuiz? finished;

  Question? get question => session == null || index >= session!.questions.length ? null : session!.questions[index];
  bool get isLast => session != null && index == session!.questions.length - 1;
  bool get canAnswer => question != null && verdict == null && !submitting && error == null;
}

/// Runs one quiz. The server marks answers and keeps the clock; this class only
/// reports choices and shows the rulings.
class QuizController extends StateNotifier<QuizState> {
  QuizController(this._backend, this._launch, {required this.relaxed}) : super(const QuizState()) {
    _load();
  }

  final Backend _backend;
  final QuizLaunch _launch;
  final bool relaxed;

  /// Tells the server the next question is on screen. Awaited before answering,
  /// so an answer can never overtake it.
  Future<void> _begun = Future.value();
  Future<void> Function()? _failed;

  Future<void> _load() => _attempt(() async {
    final session = await _backend.startQuiz(_launch, relaxed: relaxed);
    if (!mounted) return;
    track('quiz_start', {'mode': _launch.mode});
    state = QuizState(session: session, index: session.index, limitMs: session.remainingMs, points: session.points, correct: session.correct);
    if (state.question == null) {
      await _finish();
    } else if (session.index > 0) {
      _begin(session.id);
    }
  });

  void _begin(String sessionId) => _begun = _backend.beginQuestion(sessionId).catchError((_) {});

  /// [optionId] is null when time runs out.
  Future<void> answer(String? optionId) async {
    if (!state.canAnswer) return;
    final s = state;
    state = QuizState(session: s.session, index: s.index, limitMs: s.limitMs, selectedId: optionId, submitting: true, points: s.points, correct: s.correct);
    await _attempt(() async {
      await _begun;
      final v = await _backend.submitAnswer(s.session!.id, s.question!.id, optionId);
      if (!mounted) return;
      state = QuizState(session: s.session, index: s.index, limitMs: s.limitMs, selectedId: v.optionId, verdict: v, points: s.points + v.points, correct: s.correct + (v.isCorrect ? 1 : 0));
    });
  }

  Future<void> next() async {
    final s = state;
    if (s.verdict == null || s.submitting) return;
    if (s.isLast) return _attempt(_finish);
    _begin(s.session!.id);
    state = QuizState(session: s.session, index: s.index + 1, limitMs: s.session!.secondsPerQuestion * 1000, points: s.points, correct: s.correct);
  }

  Future<void> _finish() async {
    final s = state;
    state = QuizState(session: s.session, index: s.index, limitMs: s.limitMs, selectedId: s.selectedId, verdict: s.verdict, submitting: true, points: s.points, correct: s.correct);
    final finished = await _backend.finishQuiz(s.session!.id);
    if (!mounted) return;
    track('quiz_finish', {'mode': _launch.mode, 'correct': s.correct});
    state = QuizState(session: s.session, index: s.index, points: s.points, correct: s.correct, finished: finished);
  }

  Future<void> _attempt(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      _failed = action;
      final s = state;
      state = QuizState(session: s.session, index: s.index, limitMs: s.limitMs, selectedId: s.selectedId, verdict: s.verdict, points: s.points, correct: s.correct, error: friendlyError(e));
    }
  }

  /// Repeats whatever failed. Every server call here is safe to repeat.
  Future<void> retry() async {
    final action = _failed;
    if (action == null) return;
    final s = state;
    state = QuizState(session: s.session, index: s.index, limitMs: s.limitMs, selectedId: s.selectedId, verdict: s.verdict, submitting: s.session != null, points: s.points, correct: s.correct);
    await _attempt(action);
  }
}

final quizControllerProvider = StateNotifierProvider.autoDispose.family<QuizController, QuizState, QuizLaunch>(
  (ref, launch) => QuizController(ref.watch(backendProvider), launch, relaxed: ref.read(relaxedTimingProvider)),
);

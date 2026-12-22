import 'dart:async';

import 'package:zakiq/data/backend.dart';
import 'package:zakiq/domain/models.dart';
import 'package:zakiq/features/voice/voice_controller.dart';

const options = [AnswerOption('a', 'Mars'), AnswerOption('b', 'Venus'), AnswerOption('c', 'Jupiter'), AnswerOption('d', 'Saturn')];

/// Marks option "b" as correct and records what the app asked for.
class FakeBackend extends Backend {
  FakeBackend({this.questionCount = 2, this.startIndex = 0});
  final int questionCount, startIndex;
  final calls = <String>[];
  bool failNext = false;

  void _maybeFail() {
    if (!failNext) return;
    failNext = false;
    throw TimeoutException('offline');
  }

  @override
  Future<Json> call(String name, [Json data = const {}]) async {
    calls.add(name);
    _maybeFail();
    return {};
  }

  @override
  Future<QuizSession> startQuiz(QuizLaunch launch, {bool relaxed = false}) async {
    calls.add('start${relaxed ? ' relaxed' : ''}');
    _maybeFail();
    return QuizSession(
      id: 's', title: 'Planets', quizId: 'planets', secondsPerQuestion: 20, index: startIndex, remainingMs: 20000, points: 0, correct: 0,
      questions: [for (var i = 0; i < questionCount; i++) Question(id: 'q$i', type: 'multiple_choice', text: 'Question number ${i + 1}: which planet is the hottest?', options: options)],
    );
  }

  @override
  Future<void> beginQuestion(String sessionId) async => calls.add('begin');

  @override
  Future<Verdict> submitAnswer(String sessionId, String questionId, String? optionId) async {
    calls.add('answer $questionId $optionId');
    _maybeFail();
    return Verdict(optionId: optionId, isCorrect: optionId == 'b', timedOut: optionId == null, points: optionId == 'b' ? 100 : 0, correctOptionId: 'b', explanation: 'Its thick air traps heat.');
  }

  @override
  Future<FinishedQuiz> finishQuiz(String sessionId) async {
    calls.add('finish');
    _maybeFail();
    return const FinishedQuiz('r', []);
  }
}

class FakeProfileService extends ProfileService {
  FakeProfileService(super.backend);

  @override
  Future<void> markNotificationsSeen(String uid) async {}
}

class FakeAuthService extends AuthService {
  FakeAuthService(super.backend);
  final signIns = <String>[];

  @override
  Future<void> signIn(String email, String password) async => signIns.add(email);
}

/// Speaks instantly; speech is injected through [hear].
class FakeVoiceEngine implements VoiceEngine {
  final spoken = <String>[];
  bool listening = false, available = true;
  void Function(String, bool)? _onHeard;
  void Function()? _onDone;

  void hear(String text) => _onHeard?.call(text, true);
  void silence() => _onDone?.call();

  @override
  Future<void> speak(String text, {required bool arabic}) async => spoken.add(text);
  @override
  Future<void> stopSpeaking() async {}
  @override
  Future<bool> listen({required bool arabic, required void Function(String, bool) onHeard, required void Function() onDone}) async {
    _onHeard = onHeard;
    _onDone = onDone;
    return listening = available;
  }

  @override
  Future<void> stopListening() async => listening = false;
}

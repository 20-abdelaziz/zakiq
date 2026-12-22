import 'package:flutter_test/flutter_test.dart';
import 'package:zakiq/data/backend.dart';
import 'package:zakiq/domain/models.dart';
import 'package:zakiq/features/quiz/quiz_controller.dart';
import 'package:zakiq/features/voice/voice_controller.dart';

import 'fakes.dart';

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('quiz', () {
    Future<(FakeBackend, QuizController)> start({int questions = 2, int index = 0, bool relaxed = false}) async {
      final backend = FakeBackend(questionCount: questions, startIndex: index);
      final quiz = QuizController(backend, const QuizLaunch.quiz('planets'), relaxed: relaxed);
      addTearDown(quiz.dispose);
      await settle();
      return (backend, quiz);
    }

    test('runs from the first question to the result', () async {
      final (backend, quiz) = await start();
      await quiz.answer('b');
      expect(quiz.state.verdict!.isCorrect, isTrue);
      expect(quiz.state.points, 100);
      await quiz.next();
      await quiz.answer('a');
      expect(quiz.state.correct, 1);
      await quiz.next();
      expect(quiz.state.finished!.resultId, 'r');
      expect(backend.calls, ['start', 'answer q0 b', 'begin', 'answer q1 a', 'finish']);
    });

    test('ignores a second tap and moving on before the ruling', () async {
      final (backend, quiz) = await start();
      await Future.wait([quiz.answer('b'), quiz.answer('a'), quiz.next()]);
      await quiz.answer('c');
      expect(backend.calls.where((c) => c.startsWith('answer')), ['answer q0 b']);
      expect(quiz.state.index, 0);
    });

    test('keeps its place and repeats the same answer after a network failure', () async {
      final (backend, quiz) = await start();
      backend.failNext = true;
      await quiz.answer('b');
      expect(quiz.state.error, isNotNull);
      expect(quiz.state.canAnswer, isFalse);
      await quiz.retry();
      expect(quiz.state.error, isNull);
      expect(quiz.state.verdict!.isCorrect, isTrue);
      expect(quiz.state.points, 100);
    });

    test('time running out is sent as no answer', () async {
      final (backend, quiz) = await start();
      await quiz.answer(null);
      expect(backend.calls.last, 'answer q0 null');
      expect(quiz.state.verdict!.timedOut, isTrue);
    });

    test('resumes where it stopped, and finishes a run that was fully answered', () async {
      final (_, quiz) = await start(index: 1);
      expect(quiz.state.index, 1);
      final (backend, done) = await start(index: 2);
      expect(done.state.finished, isNotNull);
      expect(backend.calls, ['start', 'finish']);
    });

    test('passes on relaxed timing', () async {
      final (backend, _) = await start(relaxed: true);
      expect(backend.calls.first, 'start relaxed');
    });
  });

  group('voice', () {
    late FakeVoiceEngine engine;
    late List<String> visited;
    late VoiceController voice;

    setUp(() {
      engine = FakeVoiceEngine();
      visited = [];
      voice = VoiceController(
        engine, arabic: () => false,
        onGlobal: (c, ar) => runGlobalCommand(
          c, arabic: ar, go: visited.add, suggested: const [],
          categories: const [Category(id: 'science', name: 'Science')],
          quizzes: const [Quiz(id: 'sci', title: 'Everyday science', categoryId: 'science', questionCount: 5), Quiz(id: 'sci_hard', title: 'Deep science', categoryId: 'science', difficulty: Difficulty.hard, questionCount: 5)],
        ),
      );
    });
    tearDown(() => voice.dispose());

    Future<void> say(String text) async {
      await voice.listen();
      engine.hear(text);
      await settle();
    }

    test('navigates, searches and starts quizzes', () async {
      await say('open the leaderboard');
      await say('search for science');
      await say('start science');
      await say('start hard science');
      expect(visited, ['/leaderboard', '/explore?category=science', '/play/quiz/sci', '/play/quiz/sci_hard']);
      expect(engine.spoken.last, contains('Deep science'));
    });

    test('says so when it does not understand', () async {
      await say('purple elephant');
      expect(visited, isEmpty);
      expect(engine.spoken.single, contains('did not understand'));
    });

    test('the top screen hears first, then hands over when it leaves', () async {
      final heard = <String>[];
      final surface = VoiceSurface(describe: (_) => 'The question', onSpeech: (h, _) { heard.add(h); return h == 'venus'; });
      voice.enter(surface);
      await say('venus');
      expect(heard, ['venus']);
      expect(engine.spoken, isEmpty);
      await say('read');
      expect(engine.spoken, ['The question']);
      expect(engine.listening, isTrue, reason: 'listens after reading');
      voice.leave(surface);
      await say('venus');
      expect(heard, ['venus', 'read']);
    });

    test('stops, pauses and resumes', () async {
      await voice.speak('Hello');
      await voice.pause();
      expect(voice.phase, VoicePhase.paused);
      await voice.resume();
      expect(engine.spoken, ['Hello', 'Hello']);
      await say('stop');
      expect(voice.phase, VoicePhase.idle);
      expect(voice.active, isFalse);
    });

    test('explains silence and a blocked microphone', () async {
      await voice.listen();
      engine.silence();
      expect(voice.phase, VoicePhase.idle);
      expect(voice.notice, contains('did not hear'));
      engine.available = false;
      await voice.listen();
      expect(voice.notice, contains('permission'));
    });

    test('late speech after stopping does nothing', () async {
      await voice.listen();
      await voice.stop();
      engine.hear('open the leaderboard');
      await settle();
      expect(visited, isEmpty);
    });
  });
}

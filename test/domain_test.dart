import 'package:cloud_functions/cloud_functions.dart';
import 'package:zakiq/core/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zakiq/core/router.dart';
import 'package:zakiq/data/providers.dart';
import 'package:zakiq/domain/coach_match.dart';
import 'package:zakiq/domain/levels.dart';
import 'package:zakiq/domain/models.dart';
import 'package:zakiq/domain/recommendations.dart';
import 'package:zakiq/domain/voice_commands.dart';
import 'package:zakiq/features/notifications/notifications_screen.dart';

Quiz quiz(String id, String category, Difficulty d, {int questions = 5, int seconds = 20}) =>
    Quiz(id: id, title: id, categoryId: category, difficulty: d, questionCount: questions, questionsPerPlay: questions, secondsPerQuestion: seconds);

const names = {'science': 'Science', 'history': 'History', 'sports': 'Sports'};
const categories = [Category(id: 'science', name: 'Science'), Category(id: 'mathematics', name: 'Mathematics'), Category(id: 'sports', name: 'Sports'), Category(id: 'general', name: 'General Knowledge')];

void main() {
  test('function errors show our own text, without the web status code', () {
    final e = FirebaseFunctionsException(code: 'failed-precondition', message: 'The AI coach is not available right now. [400]');
    expect(friendlyError(e), 'The AI coach is not available right now.');
    expect(friendlyError(FirebaseFunctionsException(code: 'internal', message: 'internal')), contains('Check your connection'));
  });

  test('levels match the server (shared vectors with functions/test/unit/scoring.test.js)', () {
    const vectors = {0: 1, 99: 1, 100: 2, 299: 2, 300: 3, 600: 4, 1000: 5, 4499: 9, 4500: 10};
    vectors.forEach((xp, level) => expect(levelForXp(xp), level, reason: '$xp XP'));
    expect(levelProgress(100), 0);
    expect(levelProgress(200), 0.5);
    expect(xpToNextLevel(250), 50);
  });

  test('week keys follow ISO years', () {
    expect(weekKey(DateTime.utc(2024, 12, 30)), '2025-W01');
    expect(weekKey(DateTime.utc(2027, 1, 1)), '2026-W53');
    expect(weekKey(DateTime.utc(2026, 1, 1)), '2026-W01');
  });

  group('recommendations', () {
    final quizzes = [
      for (final c in ['science', 'history', 'sports'])
        for (final d in Difficulty.values) quiz('${c}_${d.name}', c, d),
    ];

    test('start with easy quizzes when nothing is known', () {
      final picks = recommend(quizzes: quizzes, progress: const Progress(), categoryNames: names);
      expect(picks.map((p) => p.quiz.id), ['science_easy', 'history_easy', 'sports_easy']);
    });

    test('put the weakest subject first and step up in strong ones', () {
      const progress = Progress(
        categories: {
          'science': CategoryProgress(10, 9, byDifficulty: {Difficulty.easy: Tally(10, 9)}),
          'history': CategoryProgress(10, 3, byDifficulty: {Difficulty.easy: Tally(10, 3)}),
        },
        bestByQuiz: {'science_easy': 90, 'history_easy': 30},
      );
      final picks = recommend(quizzes: quizzes, progress: progress, categoryNames: names);
      expect(picks[0].quiz.id, 'history_easy');
      expect(picks[0].reason, contains('30%'));
      expect(picks[1].quiz.id, 'science_medium');
      expect(picks[2].quiz.id, 'sports_easy');
    });

    test('ignore a subject with too few answers and never repeat a perfect quiz', () {
      const few = Progress(categories: {'science': CategoryProgress(2, 0)});
      expect(recommend(quizzes: quizzes, progress: few, categoryNames: names).any((p) => p.quiz.categoryId == 'science'), isFalse);
      const perfect = Progress(categories: {'science': CategoryProgress(5, 3, byDifficulty: {Difficulty.easy: Tally(5, 3)})}, bestByQuiz: {'science_easy': 100});
      expect(recommend(quizzes: quizzes, progress: perfect, categoryNames: names).any((p) => p.quiz.id == 'science_easy'), isFalse);
    });
  });

  test('the coach respects subject, level and time', () {
    final list = [quiz('e', 'science', Difficulty.easy), quiz('m', 'science', Difficulty.medium), quiz('long', 'science', Difficulty.medium, questions: 30, seconds: 60), quiz('h', 'history', Difficulty.medium)];
    List<String> match({bool challenge = false, int minutes = 5, String? category = 'science'}) =>
        matchQuizzes(list, progress: const Progress(), categoryId: category, level: Difficulty.easy, challenge: challenge, minutes: minutes).map((q) => q.id).toList();
    expect(match().first, 'e');
    expect(match(challenge: true).first, 'm');
    expect(match(), isNot(contains('long')));
    expect(match(minutes: 60), contains('long'));
    expect(match(), isNot(contains('h')));
  });

  group('voice commands', () {
    test('navigation in English and Arabic', () {
      const spoken = {
        'Go home': VoiceIntent.home, 'open the leaderboard': VoiceIntent.ranks, 'show my profile': VoiceIntent.profile, 'daily challenge please': VoiceIntent.daily,
        'stop': VoiceIntent.stop, 'pause': VoiceIntent.pause, 'read the question': VoiceIntent.read, 'next': VoiceIntent.next,
        'الرئيسية': VoiceIntent.home, 'الترتيب': VoiceIntent.ranks, 'تحدي اليوم': VoiceIntent.daily, 'توقف': VoiceIntent.stop, 'اقرأ السؤال': VoiceIntent.read, 'التالي': VoiceIntent.next, 'مساعدة': VoiceIntent.help,
      };
      spoken.forEach((text, intent) => expect(parseCommand(text).intent, intent, reason: text));
    });

    test('starting and searching carry the subject', () {
      expect(parseCommand('start science').query, 'science');
      expect(parseCommand('start science').intent, VoiceIntent.startQuiz);
      expect(parseCommand('search for sports').query, 'sports');
      expect(matchCategory('sports', categories)?.id, 'sports');
      expect(matchCategory('general', categories)?.id, 'general');
      expect(matchCategory(parseCommand('ابدأ علوم').query, categories)?.id, 'science');
      expect(matchCategory(parseCommand('ابحث عن الرياضيات').query, categories)?.id, 'mathematics');
      expect(matchCategory(parseCommand('ابدأ رياضة').query, categories)?.id, 'sports');
      expect(matchCategory('cooking', categories), isNull);
    });

    test('answers by letter, position, or their own words', () {
      const options = [AnswerOption('x', 'Mars'), AnswerOption('y', 'Venus'), AnswerOption('z', 'Jupiter')];
      String? pick(String s) => matchAnswer(s, options)?.id;
      expect(pick('B'), 'y');
      expect(pick('option three'), 'z');
      expect(pick('الأول'), 'x');
      expect(pick('الإجابة رقم اتنين'), 'y');
      expect(pick('I choose jupiter'), 'z');
      expect(pick('mars or venus'), isNull);
      expect(pick('what'), isNull);
    });

    test('numeric answers beat positions', () {
      const options = [AnswerOption('x', '3'), AnswerOption('y', '2'), AnswerOption('z', '7')];
      expect(matchAnswer('2', options)?.id, 'y');
    });

    test('true and false, without guessing', () {
      const options = [AnswerOption('true', 'True'), AnswerOption('false', 'False')];
      expect(matchAnswer('صح', options)?.id, 'true');
      expect(matchAnswer('غلط', options)?.id, 'false');
      expect(matchAnswer('yes', options)?.id, 'true');
      expect(matchAnswer('true or false', options), isNull);
    });
  });

  test('visitors land on the right screen', () {
    String? go(SessionStage s, String l) => redirectFor(s, Uri.parse(l));
    expect(go(SessionStage.signedOut, '/home'), '/welcome');
    expect(go(SessionStage.signedOut, '/sign-in'), isNull);
    expect(go(SessionStage.preparing, '/quiz/a'), '/preparing?from=%2Fquiz%2Fa');
    expect(go(SessionStage.member, '/preparing?from=%2Fquiz%2Fa'), '/quiz/a');
    expect(go(SessionStage.member, '/sign-in'), '/home');
    expect(go(SessionStage.member, '/home'), isNull);
    expect(go(SessionStage.guest, '/sign-up'), isNull, reason: 'guests may upgrade');
    expect(go(SessionStage.guest, '/welcome'), '/home');
  });

  test('notifications can only open known screens', () {
    expect(isSafeRoute('/rooms/ABC234'), isTrue);
    expect(isSafeRoute('/home'), isTrue);
    for (final bad in ['https://evil.example', '//evil.example', '/admin', '/settings', '/rooms/../admin', '']) {
      expect(isSafeRoute(bad), isFalse, reason: bad);
    }
  });

  test('a lapsed streak shows as zero', () {
    AppUser user(String last) => AppUser.fromJson('u', {'streak': 4, 'lastActiveDate': last});
    final now = DateTime.utc(2026, 5, 10, 12);
    expect(user('2026-05-10').currentStreak(now), 4);
    expect(user('2026-05-09').currentStreak(now), 4);
    expect(user('2026-05-08').currentStreak(now), 0);
  });
}

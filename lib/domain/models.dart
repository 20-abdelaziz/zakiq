import 'package:cloud_firestore/cloud_firestore.dart';

typedef Json = Map<String, dynamic>;

/// Callable results arrive as untyped maps; this makes them typed.
Json asJson(Object? value) =>
    value is Map ? value.map((k, v) => MapEntry(k.toString(), v)) : <String, dynamic>{};

List<Json> asJsonList(Object? value) =>
    value is List ? value.map(asJson).toList() : const [];

int asInt(Object? value) => value is num ? value.round() : 0;

DateTime? asDate(Object? value) => value is Timestamp ? value.toDate() : null;

enum Difficulty {
  easy('Easy'),
  medium('Medium'),
  hard('Hard');

  const Difficulty(this.label);
  final String label;

  static Difficulty parse(Object? value) =>
      values.asNameMap()[value] ?? Difficulty.easy;
}

class Category {
  const Category({required this.id, required this.name, this.description = '', this.icon = '', this.color = '#0C6B69', this.order = 0});

  factory Category.fromJson(String id, Json d) => Category(
    id: id, name: d['name'] ?? id, description: d['description'] ?? '',
    icon: d['icon'] ?? '', color: d['color'] ?? '#0C6B69', order: asInt(d['order']),
  );

  final String id, name, description, icon, color;
  final int order;
}

class Quiz {
  const Quiz({
    required this.id, required this.title, required this.categoryId, this.description = '',
    this.difficulty = Difficulty.easy, this.secondsPerQuestion = 20, this.questionsPerPlay = 5,
    this.questionCount = 0, this.published = true,
  });

  factory Quiz.fromJson(String id, Json d) => Quiz(
    id: id, title: d['title'] ?? '', description: d['description'] ?? '', categoryId: d['categoryId'] ?? '',
    difficulty: Difficulty.parse(d['difficulty']), secondsPerQuestion: asInt(d['secondsPerQuestion']),
    questionsPerPlay: asInt(d['questionsPerPlay']), questionCount: asInt(d['questionCount']), published: d['published'] == true,
  );

  final String id, title, description, categoryId;
  final Difficulty difficulty;
  final int secondsPerQuestion, questionsPerPlay, questionCount;
  final bool published;

  /// What one run contains: the pool can be smaller than the per-play setting.
  int get length => questionCount < questionsPerPlay ? questionCount : questionsPerPlay;
  int get minutes => ((length * secondsPerQuestion) / 60).ceil().clamp(1, 999);
}

class AnswerOption {
  const AnswerOption(this.id, this.text);
  factory AnswerOption.fromJson(Json d) => AnswerOption(d['id'] ?? '', d['text'] ?? '');
  final String id, text;
  Json toJson() => {'id': id, 'text': text};
}

/// A question as players see it. Correct answers exist only in [Verdict],
/// [ReviewItem] and the admin editor.
class Question {
  const Question({required this.id, required this.type, required this.text, required this.options, this.imageUrl});

  factory Question.fromJson(Json d) => Question(
    id: d['id'] ?? '', type: d['type'] ?? 'multiple_choice', text: d['text'] ?? '', imageUrl: d['imageUrl'],
    options: asJsonList(d['options']).map(AnswerOption.fromJson).toList(),
  );

  final String id, type, text;
  final String? imageUrl;
  final List<AnswerOption> options;
}

class QuizSession {
  const QuizSession({
    required this.id, required this.title, required this.quizId, required this.secondsPerQuestion, required this.questions,
    required this.index, required this.remainingMs, required this.points, required this.correct, this.roomCode,
  });

  factory QuizSession.fromJson(Json d) => QuizSession(
    id: d['sessionId'], title: d['title'] ?? '', quizId: d['quizId'] ?? '', secondsPerQuestion: asInt(d['secondsPerQuestion']),
    questions: asJsonList(d['questions']).map(Question.fromJson).toList(), index: asInt(d['index']),
    remainingMs: asInt(d['remainingMs']), points: asInt(d['points']), correct: asInt(d['correct']), roomCode: d['roomCode'],
  );

  final String id, title, quizId;
  final String? roomCode;
  final int secondsPerQuestion, index, remainingMs, points, correct;
  final List<Question> questions;
}

/// The server's ruling on one answer.
class Verdict {
  const Verdict({required this.isCorrect, required this.timedOut, required this.points, required this.correctOptionId, required this.explanation, this.optionId});

  factory Verdict.fromJson(Json d) => Verdict(
    optionId: d['optionId'], isCorrect: d['isCorrect'] == true, timedOut: d['timedOut'] == true,
    points: asInt(d['points']), correctOptionId: d['correctOptionId'] ?? '', explanation: d['explanation'] ?? '',
  );

  final String? optionId;
  final bool isCorrect, timedOut;
  final int points;
  final String correctOptionId, explanation;
}

class ReviewItem {
  ReviewItem.fromJson(Json d) : question = Question.fromJson(d), verdict = Verdict.fromJson(d);
  final Question question;
  final Verdict verdict;
}

class QuizResult {
  QuizResult.fromJson(this.id, Json d)
    : uid = d['uid'] ?? '', username = d['username'] ?? '', title = d['title'] ?? '', quizId = d['quizId'] ?? '',
      mode = d['mode'] ?? 'quiz', categoryId = d['categoryId'], roomCode = d['roomCode'],
      difficulty = Difficulty.parse(d['difficulty']), correct = asInt(d['correct']), total = asInt(d['total']),
      percent = asInt(d['percent']), points = asInt(d['points']), xp = asInt(d['xp']), durationMs = asInt(d['durationMs']),
      level = asInt(d['level']), levelBefore = asInt(d['levelBefore']), streak = asInt(d['streak']), isReplay = d['isReplay'] == true,
      xpParts = asJson(d['xpParts']).map((k, v) => MapEntry(k, asInt(v))),
      review = asJsonList(d['review']).map(ReviewItem.fromJson).toList(), createdAt = asDate(d['createdAt']);

  final String id, uid, username, title, quizId, mode;
  final String? categoryId, roomCode;
  final Difficulty difficulty;
  final int correct, total, percent, points, xp, durationMs, level, levelBefore, streak;
  final bool isReplay;
  final Map<String, int> xpParts;
  final List<ReviewItem> review;
  final DateTime? createdAt;
}

class AppUser {
  AppUser.fromJson(this.uid, Json d)
    : username = d['username'] ?? '', fullName = d['fullName'] ?? '', bio = d['bio'] ?? '', email = d['email'],
      photoUrl = d['photoUrl'], isGuest = d['isGuest'] == true, xp = asInt(d['xp']), level = asInt(d['level']),
      streak = asInt(d['streak']), longestStreak = asInt(d['longestStreak']), lastActiveDate = d['lastActiveDate'],
      lastDailyDate = d['lastDailyDate'], stats = asJson(d['stats']).map((k, v) => MapEntry(k, asInt(v))),
      badgeIds = List<String>.from(d['badgeIds'] ?? const []), voiceMethod = asJson(d['voiceAccess'])['method'],
      notificationPrefs = asJson(d['notificationPrefs']).map((k, v) => MapEntry(k, v == true)),
      notificationsSeenAt = asDate(d['notificationsSeenAt']);

  final String uid, username, fullName, bio;
  final String? email, photoUrl, lastActiveDate, lastDailyDate, voiceMethod;
  final bool isGuest;
  final int xp, level, streak, longestStreak;
  final Map<String, int> stats;
  final List<String> badgeIds;
  final Map<String, bool> notificationPrefs;
  final DateTime? notificationsSeenAt;

  int stat(String key) => stats[key] ?? 0;
  bool get voiceUnlocked => voiceMethod != null;

  /// The stored streak is only reset on the next quiz, so a lapsed one shows as 0.
  int currentStreak(DateTime now) =>
      lastActiveDate == dayKey(now) || lastActiveDate == dayKey(now.subtract(const Duration(days: 1))) ? streak : 0;
}

/// UTC day, matching functions/lib/dates.js.
String dayKey(DateTime time) => time.toUtc().toIso8601String().substring(0, 10);

class Tally {
  const Tally(this.answered, this.correct);
  factory Tally.fromJson(Object? v) { final d = asJson(v); return Tally(asInt(d['answered']), asInt(d['correct'])); }
  final int answered, correct;
  double get accuracy => answered == 0 ? 0 : correct / answered;
}

class CategoryProgress extends Tally {
  const CategoryProgress(super.answered, super.correct, {this.timeMs = 0, this.byDifficulty = const {}});

  factory CategoryProgress.fromJson(Object? v) {
    final d = asJson(v);
    return CategoryProgress(asInt(d['answered']), asInt(d['correct']), timeMs: asInt(d['timeMs']),
      byDifficulty: {for (final x in Difficulty.values) x: Tally.fromJson(d[x.name])});
  }

  final int timeMs;
  final Map<Difficulty, Tally> byDifficulty;
  double get averageSeconds => answered == 0 ? 0 : timeMs / answered / 1000;
}

class Progress {
  const Progress({this.categories = const {}, this.bestByQuiz = const {}});

  factory Progress.fromJson(Json d) => Progress(
    categories: asJson(d['categories']).map((k, v) => MapEntry(k, CategoryProgress.fromJson(v))),
    bestByQuiz: asJson(d['quizzes']).map((k, v) => MapEntry(k, asInt(asJson(v)['best']))),
  );

  final Map<String, CategoryProgress> categories;
  final Map<String, int> bestByQuiz;
}

class LeaderEntry {
  LeaderEntry.fromJson(this.uid, Json d)
    : username = d['username'] ?? 'Player', photoUrl = d['photoUrl'], xp = asInt(d['xp']), level = asInt(d['level']);
  final String uid, username;
  final String? photoUrl;
  final int xp, level;
}

class Achievement {
  Achievement.fromJson(this.id, Json d)
    : title = d['title'] ?? '', description = d['description'] ?? '', icon = d['icon'] ?? '',
      metric = d['metric'] ?? '', threshold = asInt(d['threshold']), order = asInt(d['order']);
  final String id, title, description, icon, metric;
  final int threshold, order;

  int current(AppUser user, Progress progress) {
    if (metric == 'level') return user.level;
    if (metric == 'longestStreak') return user.longestStreak;
    if (metric.startsWith('category:')) return progress.categories[metric.substring(9)]?.correct ?? 0;
    return user.stat(metric);
  }
}

class DailyChallenge {
  DailyChallenge.fromJson(Json d)
    : date = d['date'] ?? '', title = d['title'] ?? '', questionCount = asInt(d['questionCount']),
      secondsPerQuestion = asInt(d['secondsPerQuestion']), bonusXp = asInt(d['bonusXp']);
  final String date, title;
  final int questionCount, secondsPerQuestion, bonusXp;
}

class AppNotification {
  AppNotification.fromJson(this.id, Json d)
    : type = d['type'] ?? '', title = d['title'] ?? '', body = d['body'] ?? '', route = d['route'] ?? '',
      isBroadcast = d['uid'] == 'all', createdAt = asDate(d['createdAt']);
  final String id, type, title, body, route;
  final bool isBroadcast;
  final DateTime? createdAt;
}

class RoomPlayer {
  RoomPlayer.fromJson(this.uid, Json d)
    : username = d['username'] ?? 'Player', photoUrl = d['photoUrl'], score = asInt(d['score']),
      correct = asInt(d['correct']), answered = asInt(d['answered']), finished = d['finished'] == true;
  final String uid, username;
  final String? photoUrl;
  final int score, correct, answered;
  final bool finished;
}

class Room {
  Room.fromJson(Json d)
    : code = d['code'] ?? '', hostId = d['hostId'] ?? '', quizTitle = d['quizTitle'] ?? '',
      difficulty = Difficulty.parse(d['difficulty']), status = d['status'] ?? '', total = asInt(d['total']),
      secondsPerQuestion = asInt(d['secondsPerQuestion']), winnerIds = List<String>.from(d['winnerIds'] ?? const []),
      endsAt = asDate(d['endsAt']),
      players = asJson(d['players']).entries.map((e) => RoomPlayer.fromJson(e.key, asJson(e.value))).toList()
        ..sort((a, b) => b.score != a.score ? b.score.compareTo(a.score) : a.username.compareTo(b.username));
  final String code, hostId, quizTitle, status;
  final Difficulty difficulty;
  final int total, secondsPerQuestion;
  final List<String> winnerIds;
  final List<RoomPlayer> players;
  final DateTime? endsAt;
}

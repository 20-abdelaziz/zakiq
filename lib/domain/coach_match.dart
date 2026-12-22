import 'models.dart';

/// Ranks real quizzes against the coach's four questions. Nothing longer than
/// the time available is ever suggested.
List<Quiz> matchQuizzes(
  List<Quiz> quizzes, {
  required Progress progress,
  required String? categoryId,
  required Difficulty level,
  required bool challenge,
  required int minutes,
  int limit = 3,
}) {
  final target = (level.index + (challenge ? 1 : 0)).clamp(0, Difficulty.values.length - 1);
  int score(Quiz q) => (q.difficulty.index - target).abs() * 1000 + (progress.bestByQuiz[q.id] ?? -1);
  final fits = quizzes.where((q) => (categoryId == null || q.categoryId == categoryId) && q.minutes <= minutes).toList()..sort((a, b) => score(a).compareTo(score(b)));
  return fits.take(limit).toList();
}

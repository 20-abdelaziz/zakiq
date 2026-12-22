import 'models.dart';

class Recommendation {
  const Recommendation(this.quiz, this.reason);
  final Quiz quiz;
  final String reason;
}

/// Too few answers say little about a subject.
const _enoughAnswers = 5;

/// Picks quizzes from what the player has actually done: weak subjects first,
/// at a level they can manage, then a harder step in strong ones. Players with
/// no history get starter quizzes, labelled as such.
List<Recommendation> recommend({
  required List<Quiz> quizzes,
  required Progress progress,
  required Map<String, String> categoryNames,
  int limit = 6,
}) {
  final playable = quizzes.where((q) => q.published && q.length > 0).toList();
  final picks = <Recommendation>[];
  final used = <String>{};

  // Least mastered first; a quiz already done perfectly has nothing left to teach.
  Quiz? best(String category, Difficulty level) {
    final options =
        playable.where((q) => q.categoryId == category && q.difficulty == level && !used.contains(q.id) && (progress.bestByQuiz[q.id] ?? 0) < 100).toList()
          ..sort((a, b) => (progress.bestByQuiz[a.id] ?? -1).compareTo(progress.bestByQuiz[b.id] ?? -1));
    return options.firstOrNull;
  }

  void add(Quiz? quiz, String reason) {
    if (quiz != null && used.add(quiz.id)) picks.add(Recommendation(quiz, reason));
  }

  final known = progress.categories.entries.where((e) => e.value.answered >= _enoughAnswers).toList()
    ..sort((a, b) => a.value.accuracy.compareTo(b.value.accuracy));

  for (final entry in known) {
    final name = categoryNames[entry.key] ?? entry.key;
    final stats = entry.value;
    final percent = (stats.accuracy * 100).round();
    final level = suitableDifficulty(stats);
    if (stats.accuracy < 0.7) {
      add(best(entry.key, level) ?? best(entry.key, Difficulty.easy), '$percent% correct in $name so far. Practise here.');
    } else {
      add(best(entry.key, level), '$percent% correct in $name. Ready for ${level.label.toLowerCase()}.');
    }
  }
  for (final quiz in playable) {
    if (picks.length >= limit) break;
    if (quiz.difficulty == Difficulty.easy && !progress.categories.containsKey(quiz.categoryId)) {
      add(quiz, known.isEmpty ? 'A good place to start' : 'You have not tried ${categoryNames[quiz.categoryId] ?? 'this'} yet');
    }
  }
  return picks.take(limit).toList();
}

/// The hardest level the player handles, moved up once they pass 80% on it and
/// down when they fall under 50%.
Difficulty suitableDifficulty(CategoryProgress stats) {
  var level = Difficulty.easy;
  for (final d in Difficulty.values) {
    final tally = stats.byDifficulty[d];
    if (tally == null || tally.answered < _enoughAnswers) continue;
    if (tally.accuracy >= 0.8) {
      level = Difficulty.values[(d.index + 1).clamp(0, Difficulty.values.length - 1)];
    } else if (tally.accuracy >= 0.5) {
      level = d;
    } else {
      level = Difficulty.values[(d.index - 1).clamp(0, Difficulty.values.length - 1)];
    }
  }
  return level;
}

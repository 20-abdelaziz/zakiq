/** Catalog and unlock rules. `npm run seed` mirrors the catalog to `achievements`. */
const category = (id, title, name) => ({
  id: `${id}_expert`, title, description: `Answer 25 ${name} questions correctly`,
  icon: id, metric: `category:${id}`, threshold: 25,
});

export const ACHIEVEMENTS = [
  { id: 'first_quiz', title: 'First Quiz Completed', description: 'Finish your first quiz', icon: 'flag', metric: 'quizzesCompleted', threshold: 1 },
  { id: 'correct_10', title: '10 Correct Answers', description: 'Answer 10 questions correctly', icon: 'check', metric: 'correctAnswers', threshold: 10 },
  { id: 'correct_100', title: 'Century', description: 'Answer 100 questions correctly', icon: 'check', metric: 'correctAnswers', threshold: 100 },
  { id: 'perfect_score', title: 'Perfect Score', description: 'Finish a quiz with every answer correct', icon: 'star', metric: 'perfectScores', threshold: 1 },
  { id: 'streak_3', title: '3-Day Streak', description: 'Play three days in a row', icon: 'fire', metric: 'longestStreak', threshold: 3 },
  { id: 'streak_7', title: '7-Day Streak', description: 'Play seven days in a row', icon: 'fire', metric: 'longestStreak', threshold: 7 },
  { id: 'quiz_master', title: 'Quiz Master', description: 'Complete 25 quizzes', icon: 'trophy', metric: 'quizzesCompleted', threshold: 25 },
  { id: 'speed_champion', title: 'Speed Champion', description: 'Score 80% or more averaging under 5 seconds an answer', icon: 'bolt', metric: 'fastQuizzes', threshold: 1 },
  { id: 'daily_5', title: 'Daily Devotee', description: 'Complete five daily challenges', icon: 'calendar', metric: 'dailyCompleted', threshold: 5 },
  { id: 'room_winner', title: 'Room Champion', description: 'Win a multiplayer room', icon: 'group', metric: 'roomsWon', threshold: 1 },
  { id: 'level_5', title: 'Rising Mind', description: 'Reach level 5', icon: 'level', metric: 'level', threshold: 5 },
  { id: 'level_10', title: 'Mastermind', description: 'Reach level 10', icon: 'level', metric: 'level', threshold: 10 },
  category('science', 'Science Expert', 'Science'),
  category('mathematics', 'Maths Expert', 'Mathematics'),
  category('programming', 'Code Expert', 'Programming'),
].map((a, order) => ({ ...a, order }));

export const FAST_AVG_MS = 5000;

export function metricValue(metric, user, categories = {}) {
  if (metric === 'level' || metric === 'longestStreak') return user[metric] ?? 0;
  if (metric.startsWith('category:')) return categories[metric.slice(9)]?.correct ?? 0;
  return user.stats?.[metric] ?? 0;
}

/** Achievements the user qualifies for but does not hold yet. */
export function newAchievements(user, categories) {
  const owned = new Set(user.badgeIds ?? []);
  return ACHIEVEMENTS.filter((a) => !owned.has(a.id) && metricValue(a.metric, user, categories) >= a.threshold);
}

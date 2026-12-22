/// Mirrors functions/lib/scoring.js. The server decides XP and level; this only
/// draws progress bars. Both sides are tested against the same values.
int xpForLevel(int level) => 50 * level * (level - 1);

int levelForXp(int xp) {
  var level = 1;
  while (xpForLevel(level + 1) <= xp) {
    level++;
  }
  return level;
}

/// Progress through the current level, from 0 to 1.
double levelProgress(int xp) {
  final level = levelForXp(xp);
  final start = xpForLevel(level);
  return (xp - start) / (xpForLevel(level + 1) - start);
}

int xpToNextLevel(int xp) => xpForLevel(levelForXp(xp) + 1) - xp;

/// The title a player earns as a level reward.
String levelTitle(int level) => switch (level) {
  >= 20 => 'Luminary',
  >= 15 => 'Sage',
  >= 10 => 'Mastermind',
  >= 7 => 'Scholar',
  >= 5 => 'Rising Mind',
  >= 3 => 'Explorer',
  _ => 'Newcomer',
};

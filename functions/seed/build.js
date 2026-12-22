import { seededRandom, shuffle } from '../lib/scoring.js';

const DESCRIPTIONS = { easy: 'A gentle start', medium: 'A step up', hard: 'For confident players' };
const TRUE_FALSE = [{ id: 'true', text: 'True' }, { id: 'false', text: 'False' }];

/** Expands the compact content table into Firestore documents. */
export function buildSeed(categoryRows, quizTable) {
  const categories = categoryRows.map(([id, name, description, icon, color], order) => ({ id, name, description, icon, color, order }));
  const quizzes = []; const questions = []; const images = new Set();
  for (const category of categories) {
    for (const [difficulty, [title, seconds, rows]] of Object.entries(quizTable[category.id])) {
      const quizId = `${category.id}_${difficulty}`;
      quizzes.push({
        id: quizId, title, description: `${DESCRIPTIONS[difficulty]} in ${category.name}.`, categoryId: category.id, difficulty,
        secondsPerQuestion: seconds, questionsPerPlay: rows.length, questionCount: rows.length, published: true,
      });
      rows.forEach(([text, answer, explanation, image], i) => {
        const boolean = typeof answer === 'boolean';
        const id = `${quizId}_${i + 1}`;
        // Option ids reach the player, so the correct one must not follow a pattern.
        const options = boolean ? TRUE_FALSE : shuffle(answer, seededRandom(id)).map((option, n) => ({ id: 'abcdef'[n], text: option }));
        if (image) images.add(image);
        questions.push({
          id, quizId, categoryId: category.id, difficulty,
          type: boolean ? 'true_false' : image ? 'image' : 'multiple_choice', text, explanation, image: image ?? null,
          options, correctOptionId: boolean ? String(answer) : options.find((o) => o.text === answer[0]).id,
        });
      });
    }
  }
  return { categories, quizzes, questions, images: [...images] };
}

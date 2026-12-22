import assert from 'node:assert/strict';
import { test } from 'node:test';

process.env.GCLOUD_PROJECT = 'demo-zakiq';
const { cleanHistory, parseReply } = await import('../../lib/ai.js');
const { isOwnAvatarUrl } = await import('../../lib/profile.js');
const { username, docId } = await import('../../lib/guard.js');

test('history always starts and ends with the learner', () => {
  const turns = cleanHistory([{ role: 'assistant', text: 'Hi' }, { role: 'user', text: 'a' }, { role: 'user', text: 'b' }]);
  assert.deepEqual(turns, [{ role: 'user', content: 'a\nb' }]);
  assert.throws(() => cleanHistory([]));
  assert.throws(() => cleanHistory([{ role: 'user', text: 'a' }, { role: 'assistant', text: 'b' }]));
  assert.throws(() => cleanHistory([{ role: 'user', text: 'x'.repeat(1001) }]));
});

test('the model cannot recommend quizzes that do not exist', () => {
  const raw = JSON.stringify({ reply: ' Try this ', recommendedQuizIds: ['real', 'invented', 'real'] });
  assert.deepEqual(parseReply(raw, new Set(['real'])), { reply: 'Try this', recommendedQuizIds: ['real'] });
  assert.throws(() => parseReply('{"reply":""}', new Set()));
  assert.throws(() => parseReply('not json', new Set()));
});

test('avatars must be the caller\'s own storage object', () => {
  const url = (host, uid) => `https://${host}/v0/b/x.appspot.com/o/avatars%2F${uid}%2Favatar?alt=media&token=t`;
  assert.ok(isOwnAvatarUrl(url('firebasestorage.googleapis.com', 'me'), 'me'));
  assert.ok(!isOwnAvatarUrl(url('firebasestorage.googleapis.com', 'other'), 'me'));
  assert.ok(!isOwnAvatarUrl(url('evil.example', 'me'), 'me'));
  assert.ok(!isOwnAvatarUrl('javascript:alert(1)', 'me'));
});

test('identifiers', () => {
  assert.equal(username(' زكي_1 '), 'زكي_1');
  assert.throws(() => username('a b c'));
  assert.throws(() => username('ab'));
  assert.throws(() => docId('a/b', 'id'));
});

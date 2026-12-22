import 'models.dart';

enum VoiceIntent { home, explore, rooms, ranks, profile, coach, notifications, back, daily, startQuiz, answer, next, read, help, stop, pause, search, unknown }

class VoiceCommand {
  const VoiceCommand(this.intent, {this.query = ''});
  final VoiceIntent intent;

  /// What follows a search or start command, e.g. "science".
  final String query;
}

/// Lower-cases, strips punctuation and evens out Arabic spelling variants.
String normalizeSpeech(String input) => input
    .toLowerCase()
    .replaceAll(RegExp('[\u064B-\u0652\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s+\-/.²³₂⁴]', unicode: true), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _phrases = <VoiceIntent, List<String>>{
  VoiceIntent.stop: ['stop', 'be quiet', 'silence', 'اسكت', 'توقف', 'وقف', 'كفايه'],
  VoiceIntent.pause: ['pause', 'wait', 'استني', 'انتظر', 'ايقاف مؤقت'],
  VoiceIntent.help: ['help', 'what can i say', 'commands', 'مساعده', 'ساعدني', 'اقول ايه'],
  VoiceIntent.read: ['read', 'repeat', 'say again', 'read the question', 'اقرا', 'كرر', 'عيد', 'اعد'],
  VoiceIntent.next: ['next', 'continue', 'التالي', 'اللي بعده', 'كمل'],
  VoiceIntent.back: ['go back', 'back', 'ارجع', 'رجوع'],
  VoiceIntent.daily: ['daily challenge', 'today s challenge', 'daily', 'التحدي اليومي', 'تحدي اليوم'],
  VoiceIntent.notifications: ['notifications', 'الاشعارات', 'اشعارات'],
  VoiceIntent.coach: ['coach', 'assistant', 'ask zaki', 'المدرب', 'المساعد', 'اسال زكي'],
  VoiceIntent.ranks: ['leaderboard', 'ranking', 'ranks', 'الترتيب', 'المتصدرين', 'لوحه الصداره'],
  VoiceIntent.rooms: ['multiplayer', 'rooms', 'play together', 'friends', 'اللعب الجماعي', 'الغرف', 'اصحابي'],
  VoiceIntent.profile: ['profile', 'my account', 'حسابي', 'الملف الشخصي', 'بروفايل'],
  VoiceIntent.explore: ['explore', 'categories', 'quizzes', 'الاقسام', 'التصنيفات', 'الاختبارات'],
  VoiceIntent.home: ['home', 'main screen', 'الرئيسيه', 'الصفحه الرئيسيه'],
};

const _searchWords = ['search for', 'search', 'find', 'look for', 'ابحث عن', 'دور علي', 'ابحث'];
const _startWords = ['start', 'play', 'open', 'begin', 'ابدا', 'العب', 'افتح', 'شغل'];

bool _hasPhrase(String speech, String phrase) => ' $speech '.contains(' $phrase ');

VoiceCommand parseCommand(String heard) {
  final speech = normalizeSpeech(heard);
  if (speech.isEmpty) return const VoiceCommand(VoiceIntent.unknown);
  for (final word in _searchWords) {
    if (speech.startsWith('$word ')) return VoiceCommand(VoiceIntent.search, query: speech.substring(word.length + 1));
  }
  for (final entry in _phrases.entries) {
    if (entry.value.any((p) => _hasPhrase(speech, p))) return VoiceCommand(entry.key);
  }
  for (final word in _startWords) {
    if (speech == word) return const VoiceCommand(VoiceIntent.startQuiz);
    if (speech.startsWith('$word ')) return VoiceCommand(VoiceIntent.startQuiz, query: speech.substring(word.length + 1));
  }
  return VoiceCommand(VoiceIntent.unknown, query: speech);
}

const _positions = <List<String>>[
  ['a', 'ay', 'hey', 'one', '1', 'first', 'الف', 'ا', 'واحد', 'الاول', 'الاولي'],
  ['b', 'be', 'bee', 'two', '2', 'second', 'باء', 'ب', 'اتنين', 'اثنين', 'التاني', 'الثاني', 'التانيه', 'الثانيه'],
  ['c', 'see', 'sea', 'three', '3', 'third', 'جيم', 'ج', 'تلاته', 'ثلاثه', 'التالت', 'الثالث', 'التالته', 'الثالثه'],
  ['d', 'dee', 'four', '4', 'fourth', 'دال', 'د', 'اربعه', 'الرابع', 'الرابعه'],
  ['e', 'five', '5', 'fifth', 'هاء', 'خمسه', 'الخامس'],
  ['f', 'six', '6', 'sixth', 'واو', 'سته', 'السادس'],
];
const _fillers = {'answer', 'option', 'choice', 'number', 'the', 'is', 'it', 'letter', 'i', 'choose', 'pick', 'select', 'اختار', 'الاجابه', 'اجابه', 'رقم', 'الاختيار', 'اختيار', 'حرف', 'هي', 'انا'};
const _trueWords = {'true', 'yes', 'right', 'صح', 'صحيح', 'صحيحه', 'نعم', 'ايوه'};
const _falseWords = {'false', 'no', 'wrong', 'غلط', 'خطا', 'خاطئه', 'لا', 'لاء'};

/// Which option was spoken, or null when unclear. The option's own words win
/// over positions, so "2" picks an answer reading "2" rather than option B.
AnswerOption? matchAnswer(String heard, List<AnswerOption> options) {
  final speech = normalizeSpeech(heard);
  if (speech.isEmpty) return null;
  final words = speech.split(' ').where((w) => !_fillers.contains(w)).toList();
  final core = words.join(' ');

  final exact = options.where((o) { final t = normalizeSpeech(o.text); return t == speech || t == core; });
  if (exact.length == 1) return exact.first;

  if (options.length == 2 && options.first.id == 'true') {
    final yes = words.any(_trueWords.contains), no = words.any(_falseWords.contains);
    if (yes != no) return options.firstWhere((o) => o.id == '$yes');
  }
  if (words.length == 1) {
    for (var i = 0; i < options.length && i < _positions.length; i++) {
      if (_positions[i].contains(core)) return options[i];
    }
  }
  final contained = options.where((o) { final t = normalizeSpeech(o.text); return t.length > 2 && _hasPhrase(speech, t); });
  return contained.length == 1 ? contained.first : null;
}

/// Finds a category by its English or Arabic name.
Category? matchCategory(String query, List<Category> categories) {
  const arabic = {
    'general': ['عامه', 'عام'], 'science': ['علوم'], 'mathematics': ['رياضيات', 'حساب', 'math', 'maths'],
    'technology': ['تكنولوجيا', 'تقنيه', 'tech'], 'history': ['تاريخ'], 'geography': ['جغرافيا'],
    'sports': ['رياضه', 'كوره', 'sport'], 'literature': ['ادب', 'books'], 'english': ['انجليزي', 'انجليزيه'],
    'programming': ['برمجه', 'coding', 'code'],
  };
  final speech = normalizeSpeech(query);
  if (speech.isEmpty) return null;
  final words = speech.split(' ').map((w) => w.startsWith('ال') ? w.substring(2) : w).toSet();
  for (final c in categories) {
    final name = normalizeSpeech(c.name);
    if (_hasPhrase(speech, name) || words.contains(name.split(' ').first)) return c;
    if ((arabic[c.id] ?? const <String>[]).any(words.contains)) return c;
  }
  return null;
}

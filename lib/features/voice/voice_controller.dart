import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../../domain/voice_commands.dart';

enum VoicePhase { idle, listening, speaking, paused }

/// The device's speech services, behind an interface so tests can stand in.
abstract class VoiceEngine {
  /// Completes when speaking ends or is stopped.
  Future<void> speak(String text, {required bool arabic});
  Future<void> stopSpeaking();

  /// Returns false if the microphone or speech recognition is unavailable.
  Future<bool> listen({required bool arabic, required void Function(String text, bool isFinal) onHeard, required void Function() onDone});
  Future<void> stopListening();
}

class DeviceVoiceEngine implements VoiceEngine {
  final _tts = FlutterTts();
  final _stt = SpeechToText();
  bool _ttsReady = false;
  void Function()? _onDone;

  @override
  Future<void> speak(String text, {required bool arabic}) async {
    if (!_ttsReady) {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setSpeechRate(kIsWeb ? 0.9 : 0.45); // Slower than default, for clarity.
      _ttsReady = true;
    }
    await _tts.setLanguage(arabic ? 'ar' : 'en-US');
    await _tts.speak(text);
  }

  @override
  Future<void> stopSpeaking() => _tts.stop();

  @override
  Future<bool> listen({required bool arabic, required void Function(String, bool) onHeard, required void Function() onDone}) async {
    _onDone = onDone;
    final ready = await _stt.initialize(
      onStatus: (s) {
        if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) _finish();
      },
      onError: (_) => _finish(),
    );
    if (!ready) return false;
    final wanted = arabic ? 'ar' : 'en';
    final locales = await _stt.locales();
    final matches = locales.where((l) => l.localeId.toLowerCase().startsWith(wanted));
    // Prefer Egyptian Arabic or US English, then any variant the device has.
    final locale = matches.where((l) => l.localeId.contains(arabic ? 'EG' : 'US')).firstOrNull ?? matches.firstOrNull;
    await _stt.listen(
      onResult: (r) => onHeard(r.recognizedWords, r.finalResult),
      listenOptions: SpeechListenOptions(
        localeId: locale?.localeId, listenFor: const Duration(seconds: 12), pauseFor: const Duration(seconds: 3), cancelOnError: true,
      ),
    );
    return true;
  }

  void _finish() {
    final done = _onDone;
    _onDone = null;
    done?.call();
  }

  @override
  Future<void> stopListening() {
    _onDone = null;
    return _stt.cancel();
  }
}

/// How the current screen takes part in voice control.
class VoiceSurface {
  const VoiceSurface({required this.describe, this.onSpeech, this.hints = const []});

  /// What "read" says.
  final String Function(bool arabic) describe;

  /// Gets first refusal on speech. Return true when handled.
  final bool Function(String heard, VoiceCommand command)? onSpeech;
  final List<String> hints;
}

/// Turns speech into actions. Listening is always started by the user, or right
/// after a quiz question is read aloud, and is always shown on screen.
class VoiceController extends ChangeNotifier {
  VoiceController(this._engine, {required bool Function() arabic, required this.onGlobal}) : _arabic = arabic;

  final VoiceEngine _engine;
  final bool Function() _arabic;

  /// Handles navigation, search and starting quizzes. Returns what to say.
  final String? Function(VoiceCommand command, bool arabic) onGlobal;

  VoicePhase phase = VoicePhase.idle;
  String heard = '';
  String? notice;

  /// True from the first use until the user stops, so quizzes know to read aloud.
  bool active = false;

  final _surfaces = <VoiceSurface>[];
  String _lastSpoken = '';
  bool _lastListens = false;
  int _turn = 0;
  bool _disposed = false;

  bool get arabic => _arabic();
  String say(String en, String ar) => arabic ? ar : en;

  void enter(VoiceSurface surface) => _surfaces.add(surface);
  void leave(VoiceSurface surface) => _surfaces.remove(surface);

  void _set(VoicePhase next, {String? message}) {
    if (_disposed) return;
    phase = next;
    notice = message;
    notifyListeners();
  }

  /// The main button: starts listening, or stops whatever is happening.
  Future<void> toggle() => phase == VoicePhase.idle || phase == VoicePhase.paused ? listen() : stop();

  Future<void> listen() async {
    final turn = ++_turn;
    active = true;
    heard = '';
    await _engine.stopSpeaking();
    _set(VoicePhase.listening);
    final ok = await _engine.listen(
      arabic: arabic,
      onHeard: (text, isFinal) {
        if (turn != _turn) return;
        heard = text;
        notifyListeners();
        if (isFinal && text.trim().isNotEmpty) {
          _turn++;
          _engine.stopListening();
          handle(text);
        }
      },
      onDone: () {
        if (turn == _turn && phase == VoicePhase.listening) {
          _set(VoicePhase.idle, message: say('I did not hear anything. Tap the microphone to try again.', 'لم أسمع شيئًا. اضغط الميكروفون للمحاولة مرة أخرى.'));
        }
      },
    );
    if (!ok && turn == _turn) {
      _set(VoicePhase.idle, message: say('Voice input is not available. Check the microphone permission in your device settings.', 'الإدخال الصوتي غير متاح. راجع إذن الميكروفون في إعدادات الجهاز.'));
    }
  }

  Future<void> speak(String text, {bool thenListen = false}) async {
    final turn = ++_turn;
    _lastSpoken = text;
    _lastListens = thenListen;
    await _engine.stopListening();
    await _engine.stopSpeaking();
    if (turn != _turn) return;
    _set(VoicePhase.speaking);
    // Question text may be in a different language from the commands.
    await _engine.speak(text, arabic: RegExp('[\u0600-\u06FF]').hasMatch(text));
    if (turn != _turn) return;
    _set(VoicePhase.idle);
    if (thenListen) await listen();
  }

  Future<void> _halt() async {
    _turn++;
    await _engine.stopSpeaking();
    await _engine.stopListening();
  }

  Future<void> pause() async {
    await _halt();
    _set(VoicePhase.paused);
  }

  Future<void> resume() => _lastSpoken.isEmpty ? listen() : speak(_lastSpoken, thenListen: _lastListens);

  Future<void> stop() async {
    active = false;
    await _halt();
    _set(VoicePhase.idle);
  }

  void handle(String text) {
    final command = parseCommand(text);
    final surface = _surfaces.lastOrNull;
    _set(VoicePhase.idle);
    switch (command.intent) {
      case VoiceIntent.stop:
        unawaited(stop());
        return;
      case VoiceIntent.pause:
        unawaited(pause());
        return;
      default:
        break;
    }
    if (surface?.onSpeech?.call(text, command) ?? false) return;
    switch (command.intent) {
      case VoiceIntent.read when surface != null:
        unawaited(speak(surface.describe(arabic), thenListen: true));
      case VoiceIntent.help:
        final hints = [...?surface?.hints, if (arabic) ...['الرئيسية', 'الأقسام', 'ابدأ علوم', 'التحدي اليومي', 'الترتيب', 'حسابي', 'توقف'] else ...['home', 'explore', 'start science', 'daily challenge', 'leaderboard', 'profile', 'stop']];
        unawaited(speak('${say('You can say', 'يمكنك أن تقول')}: ${hints.join(', ')}.', thenListen: true));
      default:
        final reply = onGlobal(command, arabic);
        unawaited(speak(reply ?? say('Sorry, I did not understand "$text". Say help to hear what you can do.', 'عذرًا، لم أفهم. قل مساعدة لتسمع الأوامر المتاحة.')));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_halt());
    super.dispose();
  }
}

final voiceEngineProvider = Provider<VoiceEngine>((_) => DeviceVoiceEngine());

/// Set by the router, which is created after this provider's dependencies.
void Function(String location)? voiceNavigate;

final voiceProvider = ChangeNotifierProvider<VoiceController>(
  (ref) => VoiceController(
    ref.watch(voiceEngineProvider),
    arabic: () => ref.read(voiceLanguageProvider) == 'ar',
    onGlobal: (command, arabic) => runGlobalCommand(
      command,
      arabic: arabic,
      go: (l) => voiceNavigate?.call(l),
      categories: ref.read(categoriesProvider).valueOrNull ?? const [],
      quizzes: ref.read(quizzesProvider).valueOrNull ?? const [],
      suggested: ref.read(recommendationsProvider)?.map((r) => r.quiz).toList() ?? const [],
    ),
  ),
);

/// Navigation, search and starting quizzes by voice. Null means not understood.
String? runGlobalCommand(
  VoiceCommand command, {
  required bool arabic,
  required void Function(String location) go,
  required List<Category> categories,
  required List<Quiz> quizzes,
  required List<Quiz> suggested,
}) {
  String t(String en, String ar) => arabic ? ar : en;
  String open(String location, String en, String ar) {
    go(location);
    return t(en, ar);
  }

  switch (command.intent) {
    case VoiceIntent.home:
      return open('/home', 'Home.', 'الرئيسية.');
    case VoiceIntent.explore:
      return open('/explore', 'Here are the categories.', 'هذه هي الأقسام.');
    case VoiceIntent.rooms:
      return open('/rooms', 'Play together.', 'اللعب الجماعي.');
    case VoiceIntent.ranks:
      return open('/leaderboard', 'Leaderboard.', 'لوحة الترتيب.');
    case VoiceIntent.profile:
      return open('/profile', 'Your profile.', 'ملفك الشخصي.');
    case VoiceIntent.coach:
      return open('/coach', 'Your coach.', 'المدرب.');
    case VoiceIntent.notifications:
      return open('/notifications', 'Notifications.', 'الإشعارات.');
    case VoiceIntent.back:
      return open('back', 'Going back.', 'رجوع.');
    case VoiceIntent.daily:
      return open('/play/daily', "Starting today's challenge.", 'نبدأ تحدي اليوم.');
    case VoiceIntent.search:
      final category = matchCategory(command.query, categories);
      if (category == null) return t('I could not find a category called ${command.query}.', 'لم أجد هذا القسم.');
      return open('/explore?category=${category.id}', 'Showing ${category.name}.', 'هذه اختبارات القسم.');
    case VoiceIntent.startQuiz:
      if (command.query.isEmpty) {
        final quiz = suggested.firstOrNull;
        if (quiz == null) return t('Say a subject, for example: start science.', 'قل اسم المادة، مثلًا: ابدأ علوم.');
        return open('/play/quiz/${quiz.id}', 'Starting ${quiz.title}.', 'نبدأ الاختبار.');
      }
      final speech = normalizeSpeech(command.query);
      final category = matchCategory(speech, categories);
      final titled = quizzes.where((q) => speech.contains(normalizeSpeech(q.title))).firstOrNull;
      final wanted = <Difficulty, List<String>>{
        Difficulty.easy: ['easy', 'سهل', 'سهله'], Difficulty.medium: ['medium', 'متوسط', 'متوسطه'], Difficulty.hard: ['hard', 'difficult', 'صعب', 'صعبه'],
      }.entries.where((e) => e.value.any(speech.split(' ').contains)).firstOrNull?.key;
      final inCategory = quizzes.where((q) => q.categoryId == category?.id && (wanted == null || q.difficulty == wanted));
      final quiz = titled ?? suggested.where((q) => q.categoryId == category?.id && (wanted == null || q.difficulty == wanted)).firstOrNull ?? inCategory.firstOrNull;
      if (quiz == null) return t('I could not find that quiz.', 'لم أجد هذا الاختبار.');
      return open('/play/quiz/${quiz.id}', 'Starting ${quiz.title}.', 'نبدأ الاختبار.');
    default:
      return null;
  }
}

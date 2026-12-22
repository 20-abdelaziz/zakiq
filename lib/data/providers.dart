import 'package:cloud_firestore/cloud_firestore.dart' hide Query;
import 'package:cloud_firestore/cloud_firestore.dart' as fs show Query;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/models.dart';
import '../domain/recommendations.dart';
import 'backend.dart';

FirebaseFirestore get _db => FirebaseFirestore.instance;

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError('Provided in main()'));
final backendProvider = Provider((_) => Backend());
final authServiceProvider = Provider((ref) => AuthService(ref.watch(backendProvider)));
final profileServiceProvider = Provider((ref) => ProfileService(ref.watch(backendProvider)));

// --- Session -----------------------------------------------------------------

/// Also fires when a guest is upgraded, unlike authStateChanges.
final authProvider = StreamProvider<User?>((_) => FirebaseAuth.instance.userChanges());
final uidProvider = Provider<String?>((ref) => ref.watch(authProvider.select((a) => a.valueOrNull?.uid)));

/// Makes sure the server-side profile exists once per sign-in.
final profileReadyProvider = FutureProvider<void>((ref) async {
  if (ref.watch(uidProvider) == null) return;
  await ref.read(authServiceProvider).ensureProfile();
});

final userProvider = StreamProvider<AppUser?>((ref) {
  final uid = ref.watch(uidProvider);
  if (uid == null) return Stream.value(null);
  return _db.doc('users/$uid').snapshots().map((s) => s.exists ? AppUser.fromJson(uid, s.data()!) : null);
});

final isAdminProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(authProvider).valueOrNull;
  return (await user?.getIdTokenResult())?.claims?['admin'] == true;
});

// --- Content -----------------------------------------------------------------

Stream<List<T>> _list<T>(fs.Query<Json> query, T Function(String, Json) parse) =>
    query.snapshots().map((s) => s.docs.map((d) => parse(d.id, d.data())).toList());

final categoriesProvider = StreamProvider<List<Category>>((ref) {
  if (ref.watch(uidProvider) == null) return const Stream.empty();
  return _list(_db.collection('categories').orderBy('order'), Category.fromJson);
});

final quizzesProvider = StreamProvider<List<Quiz>>((ref) {
  if (ref.watch(uidProvider) == null) return const Stream.empty();
  return _list(_db.collection('quizzes').where('published', isEqualTo: true), Quiz.fromJson).map(
    (list) => list.where((q) => q.length > 0).toList()..sort((a, b) => a.difficulty.index.compareTo(b.difficulty.index)),
  );
});

final achievementsProvider = StreamProvider<List<Achievement>>((ref) {
  if (ref.watch(uidProvider) == null) return const Stream.empty();
  return _list(_db.collection('achievements').orderBy('order'), Achievement.fromJson);
});

/// Keyed by UTC day, so the card refreshes after midnight.
final dailyProvider = FutureProvider<DailyChallenge>((ref) async {
  ref.watch(uidProvider);
  return DailyChallenge.fromJson(await ref.watch(backendProvider).call('getDailyChallenge'));
});

// --- The player --------------------------------------------------------------

final progressProvider = StreamProvider<Progress>((ref) {
  final uid = ref.watch(uidProvider);
  if (uid == null) return const Stream.empty();
  return _db.doc('user_progress/$uid').snapshots().map((s) => Progress.fromJson(s.data() ?? const {}));
});

final resultsProvider = StreamProvider<List<QuizResult>>((ref) {
  final uid = ref.watch(uidProvider);
  if (uid == null) return const Stream.empty();
  return _list(_db.collection('results').where('uid', isEqualTo: uid).orderBy('createdAt', descending: true).limit(30), QuizResult.fromJson);
});

final resultProvider = FutureProvider.autoDispose.family<QuizResult?, String>((ref, id) async {
  final snap = await _db.doc('results/$id').get();
  return snap.exists ? QuizResult.fromJson(id, snap.data()!) : null;
});

final badgeDatesProvider = StreamProvider<Map<String, DateTime?>>((ref) {
  final uid = ref.watch(uidProvider);
  if (uid == null) return const Stream.empty();
  return _db.collection('badges').where('uid', isEqualTo: uid).snapshots().map(
    (s) => {for (final d in s.docs) d['achievementId'] as String: asDate(d.data()['unlockedAt'])},
  );
});

final recommendationsProvider = Provider<List<Recommendation>?>((ref) {
  final quizzes = ref.watch(quizzesProvider).valueOrNull;
  final progress = ref.watch(progressProvider).valueOrNull;
  final categories = ref.watch(categoriesProvider).valueOrNull;
  if (quizzes == null || progress == null || categories == null) return null;
  return recommend(quizzes: quizzes, progress: progress, categoryNames: {for (final c in categories) c.id: c.name});
});

final notificationsProvider = StreamProvider<List<AppNotification>>((ref) {
  final uid = ref.watch(uidProvider);
  if (uid == null) return const Stream.empty();
  return _list(_db.collection('notifications').where('uid', whereIn: [uid, 'all']).orderBy('createdAt', descending: true).limit(50), AppNotification.fromJson);
});

final unreadProvider = Provider<int>((ref) {
  final user = ref.watch(userProvider).valueOrNull;
  if (user == null) return 0;
  final seen = user.notificationsSeenAt;
  final items = ref.watch(notificationsProvider).valueOrNull ?? const [];
  return items.where((n) => n.createdAt != null && (seen == null || n.createdAt!.isAfter(seen))).length;
});

// --- Competition -------------------------------------------------------------

/// ISO week key, matching functions/lib/dates.js.
String weekKey(DateTime time) {
  final t = time.toUtc();
  final thursday = DateTime.utc(t.year, t.month, t.day + 4 - t.weekday);
  final week = (thursday.difference(DateTime.utc(thursday.year)).inDays ~/ 7) + 1;
  return '${thursday.year}-W${week.toString().padLeft(2, '0')}';
}

String weeklyBoard() => 'week_${weekKey(DateTime.now())}';
String monthlyBoard() => 'month_${dayKey(DateTime.now()).substring(0, 7)}';

final leaderboardProvider = StreamProvider.autoDispose.family<List<LeaderEntry>, String>((ref, board) {
  if (ref.watch(uidProvider) == null) return const Stream.empty();
  return _list(_db.collection('leaderboard/$board/entries').orderBy('xp', descending: true).limit(100), LeaderEntry.fromJson);
});

/// The player's place, counted on the server so it works beyond the top 100.
final myRankProvider = FutureProvider.autoDispose.family<int?, String>((ref, board) async {
  final uid = ref.watch(uidProvider);
  ref.watch(leaderboardProvider(board)); // Recount whenever the board moves.
  if (uid == null) return null;
  final entries = _db.collection('leaderboard/$board/entries');
  final mine = await entries.doc(uid).get();
  if (!mine.exists) return null;
  final ahead = await entries.where('xp', isGreaterThan: mine['xp']).count().get();
  return (ahead.count ?? 0) + 1;
});

final roomProvider = StreamProvider.autoDispose.family<Room?, String>(
  (ref, code) => _db.doc('rooms/$code').snapshots().map((s) => s.exists ? Room.fromJson(s.data()!) : null),
);

// --- Device settings ---------------------------------------------------------

/// A setting kept on this device only.
class Setting<T extends Object> extends StateNotifier<T> {
  Setting(this._prefs, this._key, T fallback) : super(_prefs.get(_key) as T? ?? fallback);
  final SharedPreferences _prefs;
  final String _key;

  void set(T value) {
    state = value;
    value is bool ? _prefs.setBool(_key, value) : _prefs.setString(_key, value as String);
  }
}

final themeModeProvider = StateNotifierProvider<Setting<String>, String>((ref) => Setting(ref.watch(prefsProvider), 'themeMode', ThemeMode.system.name));
final relaxedTimingProvider = StateNotifierProvider<Setting<bool>, bool>((ref) => Setting(ref.watch(prefsProvider), 'relaxedTiming', false));
final voiceOnProvider = StateNotifierProvider<Setting<bool>, bool>((ref) => Setting(ref.watch(prefsProvider), 'voiceOn', true));
final voiceLanguageProvider = StateNotifierProvider<Setting<String>, String>((ref) => Setting(ref.watch(prefsProvider), 'voiceLanguage', 'en'));

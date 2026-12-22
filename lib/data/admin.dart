import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart' hide Query;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models.dart';

FirebaseFirestore get _db => FirebaseFirestore.instance;

/// A question with its answer key. Security rules let admins alone read these.
class AdminQuestion {
  AdminQuestion.fromJson(this.id, Json d)
    : question = Question.fromJson({...d, 'id': id}), correctOptionId = d['correctOptionId'] ?? '', explanation = d['explanation'] ?? '';
  final String id, correctOptionId, explanation;
  final Question question;
}

class Report {
  Report.fromJson(this.id, Json d)
    : questionId = d['questionId'] ?? '', quizId = d['quizId'] ?? '', questionText = d['questionText'] ?? '', reason = d['reason'] ?? '', createdAt = asDate(d['createdAt']);
  final String id, questionId, quizId, questionText, reason;
  final DateTime? createdAt;
}

/// Direct writes that the security rules allow for admins only.
class AdminService {
  String newId(String collection) => _db.collection(collection).doc().id;

  Future<void> saveCategory(String? id, Json data) => _db.collection('categories').doc(id).set(data, SetOptions(merge: true));

  /// Refuses while quizzes still use the category, so none is left orphaned.
  Future<bool> deleteCategory(String id) async {
    final used = await _db.collection('quizzes').where('categoryId', isEqualTo: id).limit(1).get();
    if (used.docs.isNotEmpty) return false;
    await _db.doc('categories/$id').delete();
    return true;
  }

  /// Questions repeat the subject and difficulty of their quiz, so both move together.
  Future<void> saveQuiz(String? id, Json data) async {
    final ref = _db.collection('quizzes').doc(id);
    if (id == null) return ref.set({...data, 'questionCount': 0, 'createdAt': FieldValue.serverTimestamp()});
    final questions = await _db.collection('questions').where('quizId', isEqualTo: id).get();
    await _batched([
      (b) => b.set(ref, data, SetOptions(merge: true)),
      for (final q in questions.docs) (b) => b.update(q.reference, {'categoryId': data['categoryId'], 'difficulty': data['difficulty']}),
    ]);
  }

  Future<void> deleteQuiz(String id) async {
    final questions = await _db.collection('questions').where('quizId', isEqualTo: id).get();
    // The quiz goes first so that nobody can start it half deleted.
    await _batched([(b) => b.delete(_db.doc('quizzes/$id')), for (final q in questions.docs) (b) => b.delete(q.reference)]);
  }

  Future<void> _batched(List<void Function(WriteBatch)> writes) async {
    for (var i = 0; i < writes.length; i += 400) {
      final batch = _db.batch();
      for (final write in writes.skip(i).take(400)) {
        write(batch);
      }
      await batch.commit();
    }
  }

  Future<void> saveQuestion(String id, Json data) => _db.doc('questions/$id').set(data, SetOptions(merge: true));
  Future<void> deleteQuestion(String id) => _db.doc('questions/$id').delete();

  Future<String> uploadImage(String questionId, Uint8List bytes, String type) async {
    final ref = FirebaseStorage.instance.ref('question_images/${questionId}_${Random().nextInt(1 << 31)}');
    await ref.putData(bytes, SettableMetadata(contentType: type));
    return ref.getDownloadURL();
  }

  Future<void> setReportStatus(String id, String status) => _db.doc('reports/$id').update({'status': status});
}

final adminProvider = Provider((_) => AdminService());

final adminCountsProvider = FutureProvider.autoDispose<Map<String, int>>((_) async {
  final day = Timestamp.fromDate(DateTime.now().subtract(const Duration(days: 1)));
  final queries = {
    'Players': _db.collection('users'),
    'Quizzes finished': _db.collection('results'),
    'Finished in 24 hours': _db.collection('results').where('createdAt', isGreaterThan: day),
    'Quizzes': _db.collection('quizzes'),
    'Questions': _db.collection('questions'),
    'Open reports': _db.collection('reports').where('status', isEqualTo: 'open'),
  };
  final counts = await Future.wait(queries.values.map((q) => q.count().get()));
  return {for (final (i, name) in queries.keys.indexed) name: counts[i].count ?? 0};
});

/// Includes drafts, which players never see.
final adminQuizzesProvider = StreamProvider.autoDispose<List<Quiz>>(
  (_) => _db.collection('quizzes').snapshots().map((s) => s.docs.map((d) => Quiz.fromJson(d.id, d.data())).toList()..sort((a, b) => a.title.compareTo(b.title))),
);

final adminQuestionsProvider = StreamProvider.autoDispose.family<List<AdminQuestion>, String>(
  (_, quizId) => _db.collection('questions').where('quizId', isEqualTo: quizId).snapshots().map((s) => s.docs.map((d) => AdminQuestion.fromJson(d.id, d.data())).toList()),
);

final adminReportsProvider = StreamProvider.autoDispose<List<Report>>(
  (_) => _db.collection('reports').where('status', isEqualTo: 'open').orderBy('createdAt', descending: true).limit(100).snapshots()
      .map((s) => s.docs.map((d) => Report.fromJson(d.id, d.data())).toList()),
);

final adminResultsProvider = StreamProvider.autoDispose.family<List<QuizResult>, String?>((_, uid) {
  final all = _db.collection('results');
  final query = uid == null ? all.orderBy('createdAt', descending: true) : all.where('uid', isEqualTo: uid).orderBy('createdAt', descending: true);
  return query.limit(50).snapshots().map((s) => s.docs.map((d) => QuizResult.fromJson(d.id, d.data())).toList());
});

final adminUsersProvider = StreamProvider.autoDispose<List<AppUser>>(
  (_) => _db.collection('users').orderBy('xp', descending: true).limit(100).snapshots().map((s) => s.docs.map((d) => AppUser.fromJson(d.id, d.data())).toList()),
);

class QuizPerformance {
  const QuizPerformance(this.plays, this.average);
  final int plays;
  final double? average;
}

final quizPerformanceProvider = FutureProvider.autoDispose.family<QuizPerformance, String>((_, quizId) async {
  final snap = await _db.collection('results').where('quizId', isEqualTo: quizId).aggregate(count(), average('percent')).get();
  return QuizPerformance(snap.count ?? 0, snap.getAverage('percent'));
});

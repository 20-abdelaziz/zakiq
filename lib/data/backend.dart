import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../core/firebase_bootstrap.dart';
import '../domain/models.dart';

/// Every trusted action goes through a Cloud Function. Tests replace this class.
class Backend {
  Future<Json> call(String name, [Json data = const {}]) async {
    final result = await functions
        .httpsCallable(name, options: HttpsCallableOptions(timeout: const Duration(seconds: 100)))
        .call<Object?>(data);
    return asJson(result.data);
  }

  Future<QuizSession> startQuiz(QuizLaunch launch, {bool relaxed = false}) async =>
      QuizSession.fromJson(await call('startQuiz', {...launch.toJson(), 'relaxed': relaxed}));

  Future<void> beginQuestion(String sessionId) => call('beginQuestion', {'sessionId': sessionId});

  Future<Verdict> submitAnswer(String sessionId, String questionId, String? optionId) async => Verdict.fromJson(
    await call('submitAnswer', {'sessionId': sessionId, 'questionId': questionId, 'optionId': optionId}),
  );

  Future<FinishedQuiz> finishQuiz(String sessionId) async {
    final data = await call('finishQuiz', {'sessionId': sessionId});
    return FinishedQuiz(
      data['resultId'],
      asJsonList(data['unlocked']).map((d) => Achievement.fromJson(d['id'], d)).toList(),
    );
  }
}

/// What to play: a quiz, today's challenge, or a room.
class QuizLaunch {
  const QuizLaunch.quiz(String this.quizId) : mode = 'quiz', roomCode = null;
  const QuizLaunch.daily() : mode = 'daily', quizId = null, roomCode = null;
  const QuizLaunch.room(String this.roomCode) : mode = 'room', quizId = null;

  final String mode;
  final String? quizId, roomCode;

  Json toJson() => {'mode': mode, if (quizId != null) 'quizId': quizId, if (roomCode != null) 'roomCode': roomCode};

  @override
  bool operator ==(Object other) => other is QuizLaunch && other.mode == mode && other.quizId == quizId && other.roomCode == roomCode;

  @override
  int get hashCode => Object.hash(mode, quizId, roomCode);
}

class FinishedQuiz {
  const FinishedQuiz(this.resultId, this.unlocked);
  final String resultId;
  final List<Achievement> unlocked;
}

class AuthService {
  AuthService(this._backend);
  final Backend _backend;
  FirebaseAuth get _auth => FirebaseAuth.instance;

  /// Name typed at sign-up, used when the profile is first created.
  String? pendingUsername;

  Future<void> signIn(String email, String password) => _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  /// Upgrades the current guest when there is one, so their progress is kept.
  Future<void> signUp(String username, String email, String password) async {
    pendingUsername = username.trim();
    final guest = _auth.currentUser;
    if (guest != null && guest.isAnonymous) {
      await guest.linkWithCredential(EmailAuthProvider.credential(email: email.trim(), password: password));
      await _upgradeGuest();
    } else {
      await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    }
    // A failed email must not fail the sign-up; it can be resent from the profile.
    try {
      await _auth.currentUser?.sendEmailVerification();
    } on FirebaseAuthException catch (e) {
      debugPrint('Verification email not sent: ${e.code}');
    }
  }

  Future<void> signInWithGoogle() async {
    final provider = GoogleAuthProvider();
    final guest = _auth.currentUser;
    if (guest != null && guest.isAnonymous) {
      kIsWeb ? await guest.linkWithPopup(provider) : await guest.linkWithProvider(provider);
      await _upgradeGuest();
    } else {
      kIsWeb ? await _auth.signInWithPopup(provider) : await _auth.signInWithProvider(provider);
    }
  }

  Future<void> _upgradeGuest() async {
    await _auth.currentUser?.getIdToken(true);
    await ensureProfile();
  }

  Future<void> signInAsGuest() => _auth.signInAnonymously();
  Future<void> sendReset(String email) => _auth.sendPasswordResetEmail(email: email.trim());

  Future<void> ensureProfile() async {
    final name = pendingUsername;
    await _backend.call('ensureProfile', {if (name != null && name.isNotEmpty) 'username': name});
    pendingUsername = null;
  }

  Future<void> changePassword(String current, String next) async {
    final user = _auth.currentUser!;
    await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: current));
    await user.updatePassword(next);
  }

  /// Proves identity again, which the server requires before deleting an account.
  Future<void> reauthenticate(String? password) async {
    final user = _auth.currentUser!;
    if (user.isAnonymous) return;
    if (user.providerData.any((p) => p.providerId == 'password')) {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password ?? ''));
    } else {
      final provider = GoogleAuthProvider();
      kIsWeb ? await user.reauthenticateWithPopup(provider) : await user.reauthenticateWithProvider(provider);
    }
    await user.getIdToken(true);
  }

  Future<void> deleteAccount() async {
    await _backend.call('deleteAccount');
    await _auth.signOut();
  }

  Future<void> signOut() => _auth.signOut();
}

class ProfileService {
  ProfileService(this._backend);
  final Backend _backend;

  Reference _avatar(String uid) => FirebaseStorage.instance.ref('avatars/$uid/avatar');

  Future<void> update(Json changes) => _backend.call('updateProfile', changes);

  Future<void> setPhoto(String uid, Uint8List bytes, String contentType) async {
    final ref = _avatar(uid);
    await ref.putData(bytes, SettableMetadata(contentType: contentType));
    await update({'photoUrl': await ref.getDownloadURL()});
  }

  Future<void> removePhoto(String uid) async {
    await update({'photoUrl': null});
    try {
      await _avatar(uid).delete();
    } on FirebaseException catch (e) {
      // Google photos have no stored file.
      if (e.code != 'object-not-found') rethrow;
    }
  }

  DocumentReference<Json> _user(String uid) => FirebaseFirestore.instance.doc('users/$uid');

  Future<void> setPreference(String uid, String key, bool value) => _user(uid).update({'notificationPrefs.$key': value});
  Future<void> markNotificationsSeen(String uid) => _user(uid).update({'notificationsSeenAt': FieldValue.serverTimestamp()});

  Future<void> report({required String uid, required String quizId, required Question question, required String reason}) =>
      FirebaseFirestore.instance.collection('reports').add({
        'uid': uid, 'quizId': quizId, 'questionId': question.id, 'questionText': question.text,
        'reason': reason, 'status': 'open', 'createdAt': FieldValue.serverTimestamp(),
      });
}

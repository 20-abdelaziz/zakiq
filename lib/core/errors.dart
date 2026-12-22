import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

const _authMessages = {
  'invalid-email': 'That email address does not look right.',
  'invalid-credential': 'The email or password is incorrect.',
  'wrong-password': 'The email or password is incorrect.',
  'user-not-found': 'The email or password is incorrect.',
  'user-disabled': 'This account has been disabled.',
  'email-already-in-use': 'An account already uses that email. Try signing in.',
  'credential-already-in-use': 'That account already exists. Sign in instead.',
  'weak-password': 'Choose a longer password, with at least 8 characters.',
  'too-many-requests': 'Too many attempts. Wait a few minutes and try again.',
  'network-request-failed': 'No connection. Check your internet and try again.',
  'operation-not-allowed': 'This sign-in method is not enabled yet.',
  'requires-recent-login': 'For your security, sign in again and retry.',
};

/// The user closed a sign-in window. Not worth an error message.
bool isCancelled(Object error) =>
    error is FirebaseAuthException &&
    const {
      'popup-closed-by-user',
      'cancelled-popup-request',
      'web-context-canceled',
      'canceled',
      'user-cancelled',
    }.contains(error.code);

/// Turns any failure into something a person can act on.
String friendlyError(Object error) {
  if (error is FirebaseAuthException) {
    return _authMessages[error.code] ?? 'Sign-in failed. Please try again.';
  }
  if (error is FirebaseFunctionsException) {
    // Our functions write their own user-facing text for these codes only.
    if (error.code == 'internal' || error.code == 'unknown') {
      return 'Could not reach the server. Check your connection and try again.';
    }
    if (error.code == 'deadline-exceeded') {
      return 'That took too long. Please try again.';
    }
    // The web SDK appends the HTTP status, such as " [400]".
    return error.message?.replaceFirst(RegExp(r'\s*\[\d{3}\]$'), '') ?? 'Something went wrong. Please try again.';
  }
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' || 'unauthorized' => 'You do not have access to this.',
      'unavailable' => 'You appear to be offline. Try again when connected.',
      'object-not-found' => 'That file no longer exists.',
      _ => 'Something went wrong. Please try again.',
    };
  }
  return 'Something went wrong. Please try again.';
}

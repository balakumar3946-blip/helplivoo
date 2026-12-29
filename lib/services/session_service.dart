import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../config.dart';

/// One support session as the expert sees it in their list.
class SessionInfo {
  final String code;
  final String customerName;
  final String topic;
  final String customerLang;
  final String status;
  final DateTime? createdAt;
  final DateTime? endedAt;
  final DateTime? answeredAt;

  SessionInfo.fromDoc(DocumentSnapshot<Map<String, dynamic>> d)
      : code = d.id,
        customerName = (d.data()?['customerName'] as String?) ?? '',
        topic = (d.data()?['topic'] as String?) ?? '',
        customerLang = (d.data()?['customerLang'] as String?) ?? 'en',
        status = (d.data()?['status'] as String?) ?? 'open',
        createdAt = (d.data()?['createdAt'] as Timestamp?)?.toDate(),
        endedAt = (d.data()?['endedAt'] as Timestamp?)?.toDate(),
        answeredAt = (d.data()?['answeredAt'] as Timestamp?)?.toDate();

  /// Call length, when it took place.
  Duration? get duration => answeredAt != null && endedAt != null
      ? endedAt!.difference(answeredAt!)
      : null;
}

/// Sessions live in Firestore under sessions/{6-digit code}.
///
/// 1. The expert creates a session (status "open") and sends the link.
/// 2. The customer opens the link, signs in anonymously and claims it
///    (status "waiting", with their name and language).
/// 3. The customer's camera publishes a WebRTC offer; the expert's phone,
///    which is watching the session, answers (status "active").
/// 4. Either side ends it (status "ended").
class SessionService {
  static final _db = FirebaseFirestore.instance;
  static CollectionReference<Map<String, dynamic>> get _col =>
      _db.collection('sessions');
  static const _timeout = Duration(seconds: 20);

  static String? get uid => FirebaseAuth.instance.currentUser?.uid;

  // ---------------- Expert ----------------

  /// Creates an open session and returns its 6-digit code.
  static Future<String> create({
    required String expertName,
    required String expertLang,
    String customerName = '',
    String topic = '',
  }) async {
    final me = uid;
    if (me == null || isAnonymous) throw Exception('Please sign in first.');
    final rnd = Random.secure();
    for (var attempt = 0; attempt < 6; attempt++) {
      final code = (100000 + rnd.nextInt(900000)).toString();
      try {
        // A taken code belongs to someone else, so the rules refuse the write
        // (it would be an update) and we try another code.
        await _col.doc(code).set(<String, dynamic>{
          'techUid': me,
          'techName': expertName,
          'techLang': expertLang,
          'customerName': customerName,
          'topic': topic,
          'status': 'open',
          'createdAt': FieldValue.serverTimestamp(),
          'expiresAt': Timestamp.fromDate(
              DateTime.now().add(AppConfig.sessionTimeout)),
        }).timeout(_timeout);
        return code;
      } on TimeoutException {
        throw Exception('Could not reach the HelpLivoo server. '
            'Check the internet connection and try again.');
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') {
          throw Exception('Database error (${e.code}): ${e.message ?? ''}');
        }
      }
    }
    throw Exception('Could not create a session (permission-denied). '
        'Check that the Firestore rules were published in Firebase.');
  }

  /// The expert's own sessions, newest first.
  static Stream<List<SessionInfo>> mySessions({int limit = 30}) {
    final me = uid;
    if (me == null) return Stream.value(const []);
    // Sorted here rather than in the query, so Firestore needs no extra index.
    return _col.where('techUid', isEqualTo: me).snapshots().map((qs) {
      final list = qs.docs.map(SessionInfo.fromDoc).toList()
        ..sort((a, b) => (b.createdAt ?? DateTime.now())
            .compareTo(a.createdAt ?? DateTime.now()));
      return list.take(limit).toList();
    });
  }

  /// Live view of one session (the invite screen waits on it).
  static Stream<SessionInfo?> watch(String code) => _col
      .doc(code)
      .snapshots()
      .map((d) => d.exists ? SessionInfo.fromDoc(d) : null);

  static Future<void> cancel(String code) =>
      _col.doc(code).update({'status': 'ended'}).catchError((_) {});

  // ---------------- Customer ----------------

  /// Customers need no account: the app signs them in anonymously.
  static Future<void> ensureCustomerSignedIn() async {
    if (FirebaseAuth.instance.currentUser != null) return;
    try {
      await FirebaseAuth.instance.signInAnonymously().timeout(_timeout);
    } on TimeoutException {
      throw Exception('Could not reach the HelpLivoo server. '
          'Check the internet connection and try again.');
    } on FirebaseAuthException catch (e) {
      throw Exception('Sign-in failed (${e.code}). '
          '${e.code == 'operation-not-allowed' ? 'Anonymous sign-in is not enabled in Firebase.' : e.message ?? ''}');
    }
  }

  /// Looks up an open session by code. Returns the expert's name.
  static Future<String> check(String code) async {
    await ensureCustomerSignedIn();
    final DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      snap = await _col.doc(code).get().timeout(_timeout);
    } on FirebaseException catch (e) {
      // The rules hide sessions that don't exist, have ended or were taken.
      if (e.code == 'permission-denied') throw const SessionError('notFound');
      throw const SessionError('network');
    } on TimeoutException {
      throw const SessionError('network');
    }
    final d = snap.data();
    if (d == null) throw const SessionError('notFound');
    final status = d['status'] as String?;
    final expires = (d['expiresAt'] as Timestamp?)?.toDate();
    if (status == 'ended' ||
        (status == 'open' && expires != null && expires.isBefore(DateTime.now()))) {
      throw const SessionError('expired');
    }
    if (status != 'open' && d['customerUid'] != uid) {
      throw const SessionError('taken');
    }
    return (d['techName'] as String?) ?? '';
  }

  /// The customer joins: their name and language go to the expert.
  static Future<void> claim(String code,
      {required String customerName, required String lang}) async {
    await ensureCustomerSignedIn();
    try {
      await _col.doc(code).update({
        'customerUid': uid,
        'customerName': customerName,
        'customerLang': lang,
        'status': 'waiting',
        'joinedAt': FieldValue.serverTimestamp(),
      }).timeout(_timeout);
    } on FirebaseException catch (e) {
      throw SessionError(e.code == 'permission-denied' ? 'taken' : 'network');
    } on TimeoutException {
      throw const SessionError('network');
    }
  }

  // ---------------- Expert accounts ----------------
  // Any email works. The address is verified with a link before first use,
  // so nobody can sign up with someone else's email.

  static bool get isAnonymous =>
      FirebaseAuth.instance.currentUser?.isAnonymous ?? true;

  static Future<void> expertSignIn(String email, String password) async {
    try {
      final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email.trim(), password: password);
      await cred.user!.reload();
      final user = FirebaseAuth.instance.currentUser!;
      if (!user.emailVerified) {
        await user.sendEmailVerification();
        await FirebaseAuth.instance.signOut();
        throw Exception('Please confirm your email first. We sent a link to '
            '${email.trim()}. Check your spam folder too.');
      }
      await user.getIdToken(true);
    } on FirebaseAuthException catch (e) {
      throw Exception(_authMessage(e));
    }
  }

  /// First-time setup: creates the account and emails a verification link.
  static Future<void> expertRegister(
      String name, String email, String password) async {
    try {
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email.trim(), password: password);
      await cred.user!.updateDisplayName(name.trim());
      await cred.user!.sendEmailVerification();
      await FirebaseAuth.instance.signOut();
    } on FirebaseAuthException catch (e) {
      throw Exception(_authMessage(e));
    }
  }

  static Future<void> resetPassword(String email) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw Exception(_authMessage(e));
    }
  }

  static String _authMessage(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-credential':
      case 'wrong-password':
      case 'user-not-found':
        return 'Email or password is incorrect.';
      case 'invalid-email':
        return 'Please check the email address.';
      case 'email-already-in-use':
        return 'An account already exists for this email. Please sign in.';
      case 'weak-password':
        return 'Please choose a password with at least 8 characters.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a few minutes and try again.';
      case 'network-request-failed':
        return 'No internet connection.';
      default:
        return e.message ?? 'Sign-in failed (${e.code}).';
    }
  }

  static bool get isExpertSignedIn {
    final u = FirebaseAuth.instance.currentUser;
    return u != null && !u.isAnonymous && u.emailVerified;
  }

  static String get expertName {
    final u = FirebaseAuth.instance.currentUser;
    final n = u?.displayName?.trim() ?? '';
    if (n.isNotEmpty) return n;
    return (u?.email ?? 'Expert').split('@').first;
  }

  static Future<void> signOut() => FirebaseAuth.instance.signOut();
}

/// A reason the customer could not join, as a translation key.
class SessionError implements Exception {
  const SessionError(this.key);
  final String key; // notFound | expired | taken | network
  @override
  String toString() => key;
}

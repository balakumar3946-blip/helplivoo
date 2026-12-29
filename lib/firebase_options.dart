// Firebase settings are passed in at build time, so no keys are stored in
// the code. The GitHub build reads them from the repository's secrets:
//   FIREBASE_API_KEY, FIREBASE_PROJECT_ID, FIREBASE_SENDER_ID,
//   FIREBASE_APP_ID (Android app) and FIREBASE_WEB_APP_ID (web page).
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

class DefaultFirebaseOptions {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _webAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
  static const _senderId = String.fromEnvironment('FIREBASE_SENDER_ID');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');

  static FirebaseOptions get currentPlatform {
    final appId = kIsWeb ? _webAppId : _appId;
    if (_apiKey.isEmpty || appId.isEmpty || _projectId.isEmpty) {
      throw UnimplementedError(
        'Firebase settings are missing. Add the FIREBASE_* secrets in GitHub '
        '(see README.md) and rebuild.',
      );
    }
    return FirebaseOptions(
      apiKey: _apiKey,
      appId: appId,
      messagingSenderId: _senderId,
      projectId: _projectId,
      authDomain: '$_projectId.firebaseapp.com',
      storageBucket: '$_projectId.firebasestorage.app',
    );
  }
}

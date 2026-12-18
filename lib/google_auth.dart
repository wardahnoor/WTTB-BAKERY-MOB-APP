import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'bakery_api.dart';

class GoogleAuth {
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void>? _googleSetup;

  static Future<String?> idToken(Uri server) async {
    final localDebug =
        kDebugMode &&
        const ['localhost', '127.0.0.1', '::1'].contains(server.host);
    if (server.scheme != 'https' && !localDebug) {
      throw const BakeryApiError(
        'Google sign-in needs an HTTPS bakery server or a USB-connected local server.',
      );
    }
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    } on FirebaseException {
      throw const BakeryApiError(
        'Google sign-in is not configured for this WTTB build.',
      );
    }

    final google = GoogleSignIn.instance;
    final firebase = FirebaseAuth.instance;
    await (_googleSetup ??= google.initialize());
    try {
      final account = await google.authenticate();
      final googleToken = account.authentication.idToken;
      if (googleToken == null) {
        throw const BakeryApiError(
          'Google did not complete sign-in. Please try again.',
        );
      }
      final result = await firebase.signInWithCredential(
        GoogleAuthProvider.credential(idToken: googleToken),
      );
      final token = await result.user?.getIdToken();
      if (token == null) {
        throw const BakeryApiError(
          'Firebase did not complete sign-in. Please try again.',
        );
      }
      return token;
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const BakeryApiError(
        'Google could not complete sign-in. Please try again.',
      );
    } on FirebaseAuthException {
      throw const BakeryApiError(
        'Firebase could not complete sign-in. Please try again.',
      );
    } finally {
      if (firebase.currentUser != null) await firebase.signOut();
    }
  }
}

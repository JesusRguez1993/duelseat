import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import 'db.dart';

class AuthService {
  AuthService._();

  static FirebaseAuth get _auth => FirebaseAuth.instance;

  static Stream<User?> get changes => _auth.authStateChanges();

  static User? get user => _auth.currentUser;

  static GoogleAuthProvider _google() =>
      GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'});

  static Future<void> signInWithGoogle() async {
    if (kIsWeb) {
      await _auth.signInWithPopup(_google());
    } else {
      await _auth.signInWithProvider(_google());
    }
  }

  static Future<void> signInWithEmail(String email, String password) =>
      _auth.signInWithEmailAndPassword(email: email.trim(), password: password);

  /// Crea la cuenta y manda el correo para verificar el email (sin verificar no se
  /// puede encontrar a la persona por su email).
  static Future<void> register(String email, String password) async {
    final c = await _auth.createUserWithEmailAndPassword(email: email.trim(), password: password);
    try {
      await _auth.setLanguageCode('es');
      await c.user?.sendEmailVerification();
    } catch (_) {}
  }

  /// Vuelve a mandar el correo de verificación.
  static Future<void> resendVerification() async {
    await _auth.setLanguageCode('es');
    await _auth.currentUser?.sendEmailVerification();
  }

  static Future<void> resetPassword(String email) async {
    await _auth.setLanguageCode('es');
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  static Future<void> signOut() => _auth.signOut();

  static bool get usesGoogle =>
      user?.providerData.any((p) => p.providerId == 'google.com') ?? false;

  /// Borra los datos personales y la cuenta. Pide reautenticación antes.
  static Future<void> deleteAccount({String? password}) async {
    final u = _auth.currentUser;
    if (u == null) return;
    if (usesGoogle) {
      if (kIsWeb) {
        await u.reauthenticateWithPopup(_google());
      } else {
        await u.reauthenticateWithProvider(_google());
      }
    } else if (password != null && u.email != null) {
      await u.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: u.email!, password: password),
      );
    }
    await Db.deleteMyData();
    await u.delete();
  }

  static String errorMessage(Object e) {
    if (e is FirebaseAuthException) {
      switch (e.code) {
        case 'invalid-email':
          return 'El email no es válido.';
        case 'user-disabled':
          return 'Esta cuenta está desactivada.';
        case 'user-not-found':
        case 'wrong-password':
        case 'invalid-credential':
          return 'Email o contraseña incorrectos.';
        case 'email-already-in-use':
          return 'Ya existe una cuenta con ese email. Prueba a entrar.';
        case 'weak-password':
          return 'La contraseña debe tener al menos 6 caracteres.';
        case 'too-many-requests':
          return 'Demasiados intentos. Espera un poco y vuelve a probar.';
        case 'popup-closed-by-user':
        case 'cancelled-popup-request':
          return 'Has cerrado la ventana de inicio de sesión.';
        case 'popup-blocked':
          return 'El navegador ha bloqueado la ventana emergente. Permítela y vuelve a probar.';
        case 'account-exists-with-different-credential':
          return 'Ya tienes cuenta con ese email usando otro método de acceso.';
        case 'requires-recent-login':
          return 'Por seguridad, cierra sesión, vuelve a entrar y repite la operación.';
        case 'network-request-failed':
          return 'Sin conexión. Revisa tu internet.';
        default:
          return e.message ?? 'Error de autenticación (${e.code}).';
      }
    }
    return 'Algo ha fallado: $e';
  }
}

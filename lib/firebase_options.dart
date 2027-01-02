import 'package:firebase_core/firebase_core.dart';

/// Entorno de compilación: `--dart-define=ENV=dev` (por defecto) o `ENV=prod`.
const String kEnv = String.fromEnvironment('ENV', defaultValue: 'dev');

bool get isProd => kEnv == 'prod';

/// Commit con el que se compiló (lo pone GitHub Actions).
const String kBuild = String.fromEnvironment('BUILD', defaultValue: 'local');

/// Configuración de Firebase. Estas claves no son secretas:
/// la seguridad la dan las reglas de Firestore.
class DefaultFirebaseOptions {
  DefaultFirebaseOptions._();

  // De momento solo web. Android/iOS se añadirán al registrar esas apps.
  static FirebaseOptions get currentPlatform => isProd ? _prodWeb : _devWeb;

  static const FirebaseOptions _devWeb = FirebaseOptions(
    apiKey: 'AIzaSyAugf7ZuiLfb4H-CcSuSSTEL-73EN2KjOA',
    authDomain: 'duelseat-dev.firebaseapp.com',
    projectId: 'duelseat-dev',
    storageBucket: 'duelseat-dev.firebasestorage.app',
    messagingSenderId: '316257964681',
    appId: '1:316257964681:web:2426ba27d0674708712c58',
  );

  static const FirebaseOptions _prodWeb = FirebaseOptions(
    apiKey: 'AIzaSyCQdf3A857rNfEi5ErO2WCc21FYV68AhiE',
    // Dominio propio: así el inicio de sesión con Google muestra "app.duelseat.com" y no
    // "duelseat-prod.firebaseapp.com". Necesita https://app.duelseat.com/__/auth/handler
    // entre los URI de redirección del cliente OAuth (Google Cloud Console), ya añadido.
    authDomain: 'app.duelseat.com',
    projectId: 'duelseat-prod',
    storageBucket: 'duelseat-prod.firebasestorage.app',
    messagingSenderId: '696893763914',
    appId: '1:696893763914:web:a8868145d20c34097a11b3',
  );
}

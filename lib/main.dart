import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'firebase_options.dart';
import 'screens/auth_gate.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const DuelsEatApp());
}

class DuelsEatApp extends StatelessWidget {
  const DuelsEatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DuelsEat',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => isProd
          ? child!
          : Banner(
              message: 'DEV',
              location: BannerLocation.topEnd,
              child: child!,
            ),
      home: const AuthGate(),
    );
  }
}

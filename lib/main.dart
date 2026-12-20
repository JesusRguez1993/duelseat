import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'firebase_options.dart';
import 'screens/auth_gate.dart';
import 'theme.dart';
import 'utils/nav.dart';
import 'utils/reload.dart';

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
      navigatorKey: appNavigator,
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      themeMode: ThemeMode.light,
      locale: const Locale('es', 'ES'),
      supportedLocales: const [Locale('es', 'ES')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      scrollBehavior: const _AppScrollBehavior(),
      builder: (context, child) {
        Widget app = child!;
        if (kIsWeb) {
          // Deslizar hacia abajo desde arriba recarga la web (trae la última versión).
          app = RefreshIndicator(
            color: AppColors.aubergine,
            backgroundColor: Colors.white,
            notificationPredicate: (n) =>
                n.metrics.axis == Axis.vertical && n.metrics.extentBefore == 0,
            onRefresh: () async {
              reloadApp();
              await Future<void>.delayed(const Duration(seconds: 2));
            },
            child: app,
          );
        }
        if (!isProd) {
          app = Banner(message: 'DEV', location: BannerLocation.topEnd, child: app);
        }
        return app;
      },
      home: const AuthGate(),
    );
  }
}

/// Todas las listas se pueden arrastrar aunque sean cortas (para poder recargar).
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());
}

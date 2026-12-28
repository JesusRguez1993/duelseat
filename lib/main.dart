import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'firebase_options.dart';
import 'l10n/i18n.dart';
import 'screens/auth_gate.dart';
import 'theme.dart';
import 'utils/back_history.dart';
import 'utils/invite_link.dart';
import 'utils/nav.dart';
import 'utils/local_store.dart';
import 'utils/reload.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Control antiabuso (App Check): solo en producción y en la web, de momento. Demuestra
  // que las peticiones vienen de nuestra app y no de un script. La clave es pública.
  if (kIsWeb && kEnv == 'prod') {
    try {
      await FirebaseAppCheck.instance.activate(
        webProvider: ReCaptchaEnterpriseProvider('6LeTu1EuAAAAABFi_h-81s39BC1qfBUCRcL5-aUG'),
      );
    } catch (_) {}
  }
  if (kIsWeb) {
    // Guarda en el navegador lo ya descargado: al abrir se ve al instante y luego se actualiza.
    try {
      FirebaseFirestore.instance.settings =
          const Settings(persistenceEnabled: true, cacheSizeBytes: 100 * 1024 * 1024);
    } catch (_) {}
  }
  // El tema elegido se recuerda en el dispositivo para no repintar toda la app al cargarlo.
  themeSetting.value = localGet('theme') ?? 'system';
  themeSetting.addListener(() => localSet('theme', themeSetting.value));
  I18n.init();
  BackHistory.init();
  InviteLink.captureFromUrl();
  runApp(const DuelsEatApp());
}

class DuelsEatApp extends StatefulWidget {
  const DuelsEatApp({super.key});

  @override
  State<DuelsEatApp> createState() => _DuelsEatAppState();
}

class _DuelsEatAppState extends State<DuelsEatApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    themeSetting.addListener(_changed);
    I18n.setting.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    themeSetting.removeListener(_changed);
    I18n.setting.removeListener(_changed);
    super.dispose();
  }

  // Botón Atrás del móvil (ver BackHistory): un observador por cada app creada.
  String? _observerKey;
  BackObserver? _observer;

  void _changed() => setState(() {});

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final platformDark =
        WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    final dark = themeSetting.value == 'dark' || (themeSetting.value == 'system' && platformDark);
    final appKey = '$dark-${I18n.lang}';
    if (appKey != _observerKey) {
      _observerKey = appKey;
      _observer = BackHistory.newObserver();
    }
    return MaterialApp(
      // Al cambiar de tema se reconstruye toda la app con los colores nuevos.
      key: ValueKey(appKey),
      title: 'DuelsEat',
      navigatorKey: appNavigator,
      navigatorObservers: [_observer!],
      debugShowCheckedModeBanner: false,
      theme: buildTheme(dark: dark),
      themeMode: ThemeMode.light,
      locale: I18n.locale,
      supportedLocales: const [Locale('es', 'ES'), Locale('en', 'GB')],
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
            backgroundColor: AppColors.surface,
            notificationPredicate: (n) =>
                n.metrics.axis == Axis.vertical && n.metrics.extentBefore == 0,
            onRefresh: () async {
              reloadApp();
              await Future<void>.delayed(const Duration(seconds: 2));
            },
            child: app,
          );
        }
        if (!isProd && !_shots) {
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

/// ?shots=1 en la web de prueba: sin la etiqueta DEV (capturas para la ficha de Google Play).
final bool _shots = kIsWeb && Uri.base.queryParameters.containsKey('shots');

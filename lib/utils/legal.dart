import 'package:url_launcher/url_launcher.dart';

import '../firebase_options.dart';

/// Abre la política de privacidad o las condiciones (páginas estáticas del hosting).
Future<void> openLegal(String page) async {
  final host = isProd ? 'duelseat-prod.web.app' : 'duelseat-dev.web.app';
  try {
    await launchUrl(Uri.https(host, '/legal/$page.html'),
        mode: LaunchMode.externalApplication);
  } catch (_) {}
}

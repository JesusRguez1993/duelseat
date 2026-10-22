import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/restaurant.dart';
import '../theme.dart';

Future<void> _open(Uri uri) async {
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Dirección, teléfono, web y email de un restaurante, con acceso directo.
class RestaurantContact extends StatelessWidget {
  final Restaurant r;
  const RestaurantContact(this.r, {super.key});

  static bool hasAny(Restaurant r) =>
      r.address.isNotEmpty ||
      r.hasLocation ||
      r.phone.isNotEmpty ||
      r.website.isNotEmpty ||
      r.email.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    if (r.address.isNotEmpty || r.hasLocation) {
      rows.add(_row(
        Icons.place_outlined,
        r.address.isNotEmpty ? r.address : 'Ver en el mapa',
        r.hasLocation
            ? () => _open(Uri.https('www.openstreetmap.org', '/', {
                  'mlat': '${r.lat}',
                  'mlon': '${r.lng}',
                  'zoom': '18',
                }))
            : null,
      ));
    }
    if (r.phone.isNotEmpty) {
      rows.add(_row(Icons.phone_outlined, r.phone,
          () => _open(Uri(scheme: 'tel', path: r.phone.replaceAll(' ', '')))));
    }
    if (r.website.isNotEmpty) {
      final url = r.website.startsWith('http') ? r.website : 'https://${r.website}';
      rows.add(_row(Icons.language_rounded,
          r.website.replaceFirst(RegExp(r'^https?://(www\.)?'), ''), () => _open(Uri.parse(url))));
    }
    if (r.email.isNotEmpty) {
      rows.add(_row(Icons.mail_outline_rounded, r.email,
          () => _open(Uri(scheme: 'mailto', path: r.email))));
    }
    return Column(mainAxisSize: MainAxisSize.min, children: rows);
  }

  Widget _row(IconData icon, String text, VoidCallback? onTap) => ListTile(
        dense: true,
        leading: Icon(icon, color: AppColors.aubergineSoft),
        title: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: onTap == null
            ? null
            : const Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.muted),
        onTap: onTap,
      );
}

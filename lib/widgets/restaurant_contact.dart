import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/restaurant.dart';
import '../services/affiliates.dart';
import '../services/metrics.dart';
import '../theme.dart';
import '../l10n/i18n.dart';

Future<void> _open(Uri uri) async {
  try {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// Botón Reservar, dirección, teléfono, web y email de un restaurante.
/// [source] indica desde qué pantalla se abre (para las métricas).
class RestaurantContact extends StatelessWidget {
  final Restaurant r;
  final String source;
  const RestaurantContact(this.r, {super.key, this.source = 'sheet'});

  /// Siempre hay algo que mostrar: como mínimo, el botón Reservar.
  static bool hasAny(Restaurant r) => r.name.trim().isNotEmpty;

  Uri get _bookingUri {
    if (r.website.isNotEmpty) {
      return Uri.parse(r.website.startsWith('http') ? r.website : 'https://${r.website}');
    }
    // Sin web conocida: búsqueda para encontrar dónde reservar.
    final q = [r.name, if (r.zone.isNotEmpty) r.zone, 'reservar'].join(' ');
    return Uri.https('www.google.com', '/search', {'q': q});
  }

  void _track(String kind) => Metrics.log(Ev.contactClick, {
        'kind': kind,
        'osmId': r.osmId,
        'source': source,
      });

  @override
  Widget build(BuildContext context) {
    void openMaps() {
      Metrics.log(Ev.mapsClick, {'osmId': r.osmId, 'source': source});
      // Google Maps: abre la app si está instalada; busca por nombre junto a la dirección
      // o las coordenadas para caer en la ficha del sitio (horarios, fotos, precios).
      _open(Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': r.address.isNotEmpty
            ? '${r.name}, ${r.address}'
            : (r.hasLocation ? '${r.name} ${r.lat},${r.lng}' : r.name),
      }));
    }

    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
        child: Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.peach,
                  foregroundColor: AppColors.aubergine,
                ),
                onPressed: () {
                  Metrics.log(Ev.bookingClick, {
                    'osmId': r.osmId,
                    'hasWebsite': r.website.isNotEmpty,
                    'source': source,
                  });
                  _open(_bookingUri);
                },
                icon: const Icon(Icons.event_available_rounded),
                label: Text(r.website.isNotEmpty ? tr('Reservar') : tr('Dónde reservar')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: openMaps,
                icon: const Icon(Icons.map_outlined),
                label: Text(tr('Horarios y fotos'), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: Text(tr('"Horarios y fotos" abre su ficha en Google Maps.'),
            textAlign: TextAlign.right, style: TextStyle(fontSize: 11, color: AppColors.muted)),
      ),
    ];
    if (r.address.isNotEmpty || r.hasLocation) {
      rows.add(_row(
        Icons.place_outlined,
        r.address.isNotEmpty ? r.address : tr('Ver en el mapa'),
        r.hasLocation
            ? () {
                _track('map');
                openMaps();
              }
            : null,
      ));
    }
    if (r.phone.isNotEmpty) {
      rows.add(_row(Icons.phone_outlined, r.phone, () {
        _track('phone');
        _open(Uri(scheme: 'tel', path: r.phone.replaceAll(' ', '')));
      }));
    }
    if (r.website.isNotEmpty) {
      rows.add(_row(
        Icons.language_rounded,
        r.website.replaceFirst(RegExp(r'^https?://(www\.)?'), ''),
        () {
          _track('web');
          _open(_bookingUri);
        },
      ));
    }
    if (r.email.isNotEmpty) {
      rows.add(_row(Icons.mail_outline_rounded, r.email, () {
        _track('email');
        _open(Uri(scheme: 'mailto', path: r.email));
      }));
    }
    rows.add(DeliveryLinks(r));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }

  Widget _row(IconData icon, String text, VoidCallback? onTap) => ListTile(
        dense: true,
        leading: Icon(icon, color: AppColors.aubergineSoft),
        title: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: onTap == null
            ? null
            : Icon(Icons.open_in_new_rounded, size: 18, color: AppColors.muted),
        onTap: onTap,
      );
}

import 'package:flutter/material.dart';

import '../logic/recommend.dart' show distanceKm;
import '../logic/sun.dart';
import '../services/catalog_service.dart';
import '../services/sun_service.dart';
import '../screens/terraces_screen.dart';
import '../l10n/i18n.dart';

/// Busca la terraza de un sitio: por su id del catálogo o, si no, por nombre y cercanía.
Future<(Terrace?, bool)> findTerrace(String placeId, String name, double lat, double lng) async {
  final list = await SunService.around(lat, lng, rings: 1);
  if (list == null) return (null, false);
  final nearby = [
    for (final t in list)
      if (distanceKm(lat, lng, t.lat, t.lng) < 0.06) t,
  ];
  final hasData = list.isNotEmpty;
  if (placeId.isNotEmpty) {
    for (final t in nearby) {
      if (t.placeId == placeId) return (t, hasData);
    }
  }
  final n = CatalogService.normalize(name).replaceAll(' ', '');
  if (n.length >= 3) {
    for (final t in nearby) {
      final tn = CatalogService.normalize(t.name).replaceAll(' ', '');
      if (tn.length >= 3 && (tn.contains(n) || n.contains(tn))) return (t, hasData);
    }
  }
  return (null, hasData);
}

/// Bloque de la ficha de un sitio: terraza, mesas y horas de sol de hoy.
class TerraceInfo extends StatefulWidget {
  final String placeId;
  final String name;
  final double? lat;
  final double? lng;
  const TerraceInfo({super.key, required this.placeId, required this.name, this.lat, this.lng});

  @override
  State<TerraceInfo> createState() => _TerraceInfoState();
}

class _TerraceInfoState extends State<TerraceInfo> {
  Future<(Terrace?, bool)>? _f;

  @override
  void initState() {
    super.initState();
    if (widget.lat != null && widget.lng != null) {
      _f = findTerrace(widget.placeId, widget.name, widget.lat!, widget.lng!);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_f == null) return const SizedBox.shrink();
    final outline = Theme.of(context).colorScheme.outline;
    return FutureBuilder<(Terrace?, bool)>(
      future: _f,
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox.shrink();
        final (t, hasData) = snap.data!;
        if (t == null) {
          if (!hasData) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(tr('Sin terraza registrada'),
                style: TextStyle(color: outline, fontSize: 13)),
          );
        }
        final now = DateTime.now();
        final iv = t.intervals(now);
        final (label, sunny) = sunSummary(iv, now);
        return InkWell(
          onTap: () => showTerraceSheet(context, t, now),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    '${sunny ? '☀️' : '⛅'} Terraza${t.isCorner ? ' en esquina' : ''}',
                    if (t.tables > 0) '${t.tables} mesas',
                    label,
                  ].join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                SunBar(iv, now, showHours: true),
                Text(
                  iv.isEmpty
                      ? tr('Hoy no le da el sol directo.')
                      : 'Sol hoy: ${iv.map((e) => '${hhmm(e.$1)}–${hhmm(e.$2)}').join(', ')}',
                  style: TextStyle(color: outline, fontSize: 13),
                ),
                if (t.isCorner)
                  Text(tr('Hace esquina: hay sol si da en cualquiera de las dos fachadas. Toca para ver cada lado.'),
                      style: TextStyle(color: outline, fontSize: 12)),
              ],
            ),
          ),
        );
      },
    );
  }
}

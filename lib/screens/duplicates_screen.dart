import 'package:flutter/material.dart';

import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// Sitios tuyos que parecen repetidos. No se toca nada solo: tú eliges cuál se queda
/// y se le suman las visitas, el historial de notas y los datos que falten del otro.
class DuplicatesScreen extends StatelessWidget {
  const DuplicatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Posibles repetidos'))),
      body: StreamBuilder<List<Restaurant>>(
        stream: Db.myRestaurantsStream(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final groups = Db.duplicateGroups(snap.data!);
          if (groups.isEmpty) {
            return EmptyState(
              emoji: '✅',
              title: tr('Sin repetidos'),
              message: tr('No vemos ningún sitio apuntado dos veces.'),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 40),
            children: [
              Text(
                tr('Mismo sitio del catálogo, o mismo nombre a menos de 150 m. '
                'Pulsa "Quedarme con este" en el que quieras conservar: se le suman las visitas, '
                'las notas anteriores y los datos que le falten, y el otro se borra.'),
                style: TextStyle(color: AppColors.muted),
              ),
              for (final g in groups)
                Card(
                  margin: const EdgeInsets.only(top: 12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        for (final r in g)
                          ListTile(
                            title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text([
                              if (r.address.isNotEmpty) r.address else if (r.zone.isNotEmpty) r.zone,
                              r.visited
                                  ? '${r.visitDates.length.clamp(1, 999)} visita(s)'
                                      '${r.lastVisit != null ? ' · última ${fmtDate(r.lastVisit)}' : ''}'
                                  : 'Quiero ir',
                              if (r.average != null) 'nota ${r.average!.toStringAsFixed(1).replaceAll('.', ',')}',
                              if (r.favorite) '❤️',
                            ].join(' · ')),
                            trailing: TextButton(
                              onPressed: () => _merge(context, r, g.where((o) => o.id != r.id).toList()),
                              child: Text(tr('Quedarme con este')),
                            ),
                          ),
                        TextButton(
                          onPressed: () async {
                            await Db.markNotSame(g);
                            if (context.mounted) showSnack(context, tr('Vale, no te lo volvemos a preguntar.'));
                          },
                          child: Text(tr('No son el mismo')),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _merge(BuildContext context, Restaurant keep, List<Restaurant> drops) async {
    final ok = await confirmDialog(
      context,
      title: trf('Fusionar en "{0}"', [keep.name]),
      message: 'Se suman las visitas y notas de ${drops.length == 1 ? 'el otro' : 'los otros ${drops.length}'} '
          'y después ${drops.length == 1 ? 'se borra' : 'se borran'}. Tu nota actual será la de este.',
      confirm: tr('Fusionar'),
    );
    if (!ok) return;
    try {
      var k = keep;
      for (final d in drops) {
        await Db.mergeRestaurants(k, d);
        // Releer para encadenar la siguiente fusión con los datos ya unidos.
        k = (await Db.myRestaurantsStream().first).firstWhere((x) => x.id == keep.id, orElse: () => k);
      }
      if (context.mounted) showSnack(context, tr('Fusionado ✅'));
    } catch (e) {
      if (context.mounted) showSnack(context, trf('No se pudo fusionar: {0}', [e]));
    }
  }
}

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../services/visit_import.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'my_restaurant_actions.dart';

/// "Por confirmar": visitas sacadas de tus reservas (seguras) y de tu cronología de
/// Google Maps (posibles). Confirmas las que sí, descartas las que no.
class VisitInboxScreen extends StatefulWidget {
  const VisitInboxScreen({super.key});

  @override
  State<VisitInboxScreen> createState() => _VisitInboxScreenState();
}

class _VisitInboxScreenState extends State<VisitInboxScreen> {
  late final Stream<List<Suggestion>> _items = VisitImport.stream();
  late final Stream<List<Restaurant>> _mine = Db.myRestaurantsStream();
  String? _busy;

  Future<void> _import() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final bytes = res?.files.single.bytes;
    if (bytes == null) return;
    setState(() => _busy = 'Leyendo el archivo…');
    try {
      final r = await VisitImport.importBytes(bytes, progress: (m) {
        if (mounted) setState(() => _busy = m);
      });
      if (mounted) {
        showSnack(context,
            'Importado (${r.kind}): ${r.added} nuevas${r.skipped > 0 ? ', ${r.skipped} ya estaban' : ''}.');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo leer el archivo: $e');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _accept(Suggestion s, List<Restaurant> mine) async {
    final key = CatalogService.normalize(s.name);
    Restaurant? existing;
    for (final r in mine) {
      if ((s.placeId.isNotEmpty && r.osmId == s.placeId) || CatalogService.normalize(r.name) == key) {
        existing = r;
        break;
      }
    }
    final dates = [...s.dates]..sort();
    if (dates.isEmpty) dates.add(DateTime.now());
    Restaurant target;
    if (existing != null) {
      var r = existing;
      for (final d in dates) {
        if (r.visitDates.any((v) => v.year == d.year && v.month == d.month && v.day == d.day)) continue;
        await Db.addVisit(r, d);
        r = Restaurant(
            id: r.id, name: r.name, visitDates: [...r.visitDates, d], status: 'visited',
            scores: r.scores, history: r.history, visitedAt: d);
      }
      target = r;
    } else {
      final draft = s.toDraft();
      final id = await Db.addMyRestaurant(
        RestaurantDraft(
          name: draft.name, zone: draft.zone, cuisine: draft.cuisine, address: draft.address,
          lat: draft.lat, lng: draft.lng, phone: draft.phone, website: draft.website,
          osmId: draft.osmId, visitedAt: dates.first,
        ),
        visited: true,
      );
      var r = Restaurant(id: id, name: s.name, visitDates: [dates.first], status: 'visited');
      for (final d in dates.skip(1)) {
        await Db.addVisit(r, d);
        r = Restaurant(id: id, name: s.name, visitDates: [...r.visitDates, d], status: 'visited');
      }
      target = r;
    }
    await VisitImport.setStatus(s.id, 'accepted');
    if (!mounted) return;
    final rate = await confirmDialog(
      context,
      title: '¡Guardado en Visitados!',
      message: '¿Lo valoras ahora? También puedes hacerlo luego desde Mis sitios.',
      confirm: 'Valorar',
      cancel: 'Luego',
    );
    if (rate && mounted) await rateMyRestaurant(context, target);
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(title: const Text('Por confirmar')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy == null ? _import : null,
        icon: const Icon(Icons.upload_file_rounded),
        label: const Text('Importar archivo'),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _mine,
        builder: (context, mineSnap) => StreamBuilder<List<Suggestion>>(
          stream: _items,
          builder: (context, snap) {
            final items = snap.data ?? const <Suggestion>[];
            final sure = items.where((s) => s.sure).toList();
            final maybe = items.where((s) => !s.sure).toList();
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              children: [
                if (_busy != null)
                  Card(
                    child: ListTile(
                      leading: const SizedBox(
                          width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 3)),
                      title: Text(_busy!),
                    ),
                  ),
                if (items.isEmpty && snap.hasData)
                  Card(
                    color: AppColors.peachSoft,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Aquí aparecen los sitios donde has estado para que los confirmes y valores.\n\n'
                        '• Reservas: importa el archivo de reservas que te preparó Claude a partir de tu correo.\n'
                        '• Ubicación: exporta tu cronología de Google Maps (Android: Ajustes → Ubicación → '
                        'Servicios de ubicación → Cronología → Exportar) e impórtala aquí. Se procesa en tu '
                        'móvil; no se sube a ningún sitio.',
                        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                      ),
                    ),
                  ),
                if (sure.isNotEmpty) SectionTitle('Seguras · por reserva (${sure.length})'),
                for (final s in sure) _card(s, mineSnap.data ?? const []),
                if (maybe.isNotEmpty) SectionTitle('Posibles · por ubicación (${maybe.length})'),
                for (final s in maybe) _card(s, mineSnap.data ?? const []),
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text('Las que confirmes se guardan en Visitados con su fecha.',
                        textAlign: TextAlign.center, style: TextStyle(color: outline, fontSize: 12)),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _card(Suggestion s, List<Restaurant> mine) {
    final outline = Theme.of(context).colorScheme.outline;
    final dates = [...s.dates]..sort((a, b) => b.compareTo(a));
    final when = dates.isEmpty
        ? ''
        : dates.length == 1
            ? [fmtDate(dates.first), if (s.time.isNotEmpty) s.time, if (s.people > 0) '${s.people} personas']
                .join(' · ')
            : '${dates.length} veces · última el ${fmtDate(dates.first)}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(s.sure ? '📅' : '📍', style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(s.name,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ],
            ),
            Text(when, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (s.cuisine.isNotEmpty || s.address.isNotEmpty)
              Text([s.cuisine, s.address].where((v) => v.isNotEmpty).join(' · '),
                  style: TextStyle(color: outline, fontSize: 13)),
            if (s.note.isNotEmpty)
              Text(s.note, style: const TextStyle(color: AppColors.aubergineSoft, fontSize: 13)),
            if (s.alternatives.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('¿O era otro de al lado?', style: TextStyle(color: outline, fontSize: 12)),
              Wrap(
                spacing: 6,
                children: [
                  for (final a in s.alternatives)
                    ActionChip(
                      label: Text('${a['name']}', style: const TextStyle(fontSize: 12)),
                      onPressed: () => VisitImport.choose(s, a),
                    ),
                ],
              ),
            ],
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => VisitImport.setStatus(s.id, 'rejected'),
                  child: const Text('No fui'),
                ),
                const SizedBox(width: 6),
                FilledButton.icon(
                  onPressed: () => _accept(s, mine),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Sí, fui'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

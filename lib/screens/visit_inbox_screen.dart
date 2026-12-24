import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../services/visit_import.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'rate_screen.dart';
import '../services/reservations.dart';
import '../l10n/i18n.dart';

/// Precarga de visitas (solo usuarios autorizados): sitios sacados de tus reservas y de tu
/// cronología de Google Maps. Nada pasa a tu app hasta que lo revisas: si fuiste, lo valoras;
/// si no, lo descartas o lo guardas en "Quiero ir".
class VisitInboxScreen extends StatefulWidget {
  const VisitInboxScreen({super.key});

  @override
  State<VisitInboxScreen> createState() => _VisitInboxScreenState();
}

class _VisitInboxScreenState extends State<VisitInboxScreen> {
  late final Stream<List<Suggestion>> _items = VisitImport.stream();
  late final Stream<List<Restaurant>> _mine = Db.myRestaurantsStream();
  String? _busy;
  final Map<String, int> _shown = {};
  bool _byCity = true;

  static String _city(Suggestion s) {
    final z = s.zone.trim();
    return z.isEmpty ? 'Sin ciudad' : z;
  }

  /// Las tarjetas de un grupo, con "Ver más" si son muchas.
  List<Widget> _cards(String key, List<Suggestion> list, List<Restaurant> mine) => [
        for (final s in list.take(_shown[key] ?? 30)) _card(s, mine),
        if (list.length > (_shown[key] ?? 30))
          TextButton(
            onPressed: () => setState(() => _shown[key] = (_shown[key] ?? 30) + 50),
            child: Text(trf('Ver más ({0} restantes)', [list.length - (_shown[key] ?? 30)])),
          ),
      ];

  /// Un grupo partido por ciudades, en orden alfabético.
  List<Widget> _byCityTiles(String k, List<Suggestion> list, List<Restaurant> mine) {
    final cities = <String, List<Suggestion>>{};
    for (final s in list) {
      cities.putIfAbsent(_city(s), () => []).add(s);
    }
    final names = cities.keys.toList()
      ..sort((a, b) {
        if (a == 'Sin ciudad') return 1;
        if (b == 'Sin ciudad') return -1;
        // Alfabético (sin tildes ni mayúsculas), para que no se muevan al ir revisando.
        return CatalogService.normalize(a).compareTo(CatalogService.normalize(b));
      });
    return [
      for (final c in names)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            key: PageStorageKey('city|$k|$c'),
            leading: const Icon(Icons.location_city_rounded),
            title: Text(c, style: const TextStyle(fontWeight: FontWeight.w800)),
            trailing: Text('${cities[c]!.length}', style: const TextStyle(fontWeight: FontWeight.w800)),
            childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            children: _cards('$k|$c', cities[c]!, mine),
          ),
        ),
    ];
  }

  /// En la cronología, primero los sitios donde más veces has estado.
  List<Suggestion> _sorted(String kind, List<Suggestion> l) {
    if (kind != 'ubicacion') return l;
    return [...l]..sort((a, b) => b.dates.length.compareTo(a.dates.length));
  }

  Future<void> _import() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final bytes = res?.files.single.bytes;
    if (bytes == null) return;
    setState(() => _busy = tr('Leyendo el archivo…'));
    try {
      final r = await VisitImport.importBytes(bytes, progress: (m) {
        if (mounted) setState(() => _busy = m);
      });
      if (mounted) {
        showSnack(context,
            'Importado (${r.kind}): ${r.added} nuevas${r.skipped > 0 ? ', ${r.skipped} ya estaban' : ''}.');
      }
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo leer el archivo: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Restaurant? _existing(Suggestion s, List<Restaurant> mine) {
    final key = CatalogService.normalize(s.name);
    for (final r in mine) {
      if ((s.placeId.isNotEmpty && r.osmId == s.placeId) || CatalogService.normalize(r.name) == key) {
        return r;
      }
    }
    return null;
  }

  /// "He ido": primero se valora (obligatorio) y después se guarda con sus fechas.
  Future<void> _went(Suggestion s, List<Restaurant> mine) async {
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: s.name,
          categories: defaultCategories,
          note: tr('Valóralo para pasarlo a tus visitados.'),
        ),
      ),
    );
    if (scores == null) return; // sin valoración no se guarda nada
    var dates = [...s.dates]..sort();
    if (s.kind != 'fui' && s.kind != 'ubicacion') dates = [];
    if (dates.isEmpty) {
      if (!mounted) return;
      final d = await showDatePicker(
        context: context,
        helpText: tr('¿Cuándo fuiste?'),
        initialDate: DateTime.now(),
        firstDate: DateTime(2000),
        lastDate: DateTime.now(),
      );
      if (d == null) return;
      dates = [d];
    }
    try {
      final existing = _existing(s, mine);
      Restaurant r;
      if (existing != null) {
        r = existing;
        if (s.cuisine.isNotEmpty && s.cuisine != existing.cuisine) {
          await Db.updateMyRestaurant(existing.id, {'cuisine': s.cuisine});
        }
        for (final d in dates) {
          if (r.visitDates.any((v) => v.year == d.year && v.month == d.month && v.day == d.day)) continue;
          await Db.addVisit(r, d);
          r = Restaurant(id: r.id, name: r.name, status: 'visited', visitDates: [...r.visitDates, d],
              scores: r.scores, history: r.history, visitedAt: d);
        }
      } else {
        final d = s.toDraft();
        final id = await Db.addMyRestaurant(
          RestaurantDraft(
            name: d.name, zone: d.zone, cuisine: d.cuisine, address: d.address, lat: d.lat,
            lng: d.lng, phone: d.phone, website: d.website, osmId: d.osmId, visitedAt: dates.first,
          ),
          visited: true,
        );
        r = Restaurant(id: id, name: s.name, status: 'visited', visitDates: [dates.first]);
        for (final x in dates.skip(1)) {
          await Db.addVisit(r, x);
          r = Restaurant(id: id, name: s.name, status: 'visited', visitDates: [...r.visitDates, x]);
        }
      }
      await Db.saveMyRating(r, scores, date: dates.last);
      await VisitImport.setStatus(s.id, 'accepted');
      if (mounted) showSnack(context, trf('"{0}" guardado en Visitados ✅', [s.name]));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    }
  }

  static const _cuisineIdeas = [
    'Española', 'Tapas', 'Mediterránea', 'Italiana', 'Japonesa', 'Asiática', 'China', 'Mexicana',
    'Peruana', 'India', 'Americana', 'Hamburguesas', 'Asador', 'Marisquería', 'Vegetariana', 'Fusión',
  ];

  /// Cambiar el tipo de cocina antes de valorarlo (se guarda con el sitio).
  Future<void> _editCuisine(Suggestion s) async {
    final c = TextEditingController(text: s.cuisine);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(trf('Tipo de cocina · {0}', [s.name]), maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: c,
                autofocus: true,
                maxLength: 40,
                decoration: InputDecoration(labelText: tr('Cocina')),
                onSubmitted: (t) => Navigator.pop(ctx, t.trim()),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final o in _cuisineIdeas)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(o, style: const TextStyle(fontSize: 12)),
                      onPressed: () => Navigator.pop(ctx, o),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('Guardar'))),
        ],
      ),
    );
    if (v == null || v == s.cuisine) return;
    try {
      await VisitImport.setCuisine(s.id, v);
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo cambiar: {0}', [e]));
    }
  }

  /// Próxima reserva: pasa a "Reservas" y, cuando llegue el día, te preguntamos si fuiste.
  Future<void> _reserve(Suggestion s) async {
    try {
      final d = s.dates.isEmpty ? DateTime.now() : s.dates.first;
      final t = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(s.time);
      await Reservations.save(Reservation(
        name: s.name,
        at: DateTime(d.year, d.month, d.day, t == null ? 21 : int.parse(t[1]!), t == null ? 0 : int.parse(t[2]!)),
        people: s.people, notes: s.note, address: s.address, zone: s.zone, cuisine: s.cuisine,
        phone: s.phone, website: s.website, placeId: s.placeId, lat: s.lat, lng: s.lng, source: 'preload',
      ));
      await VisitImport.setStatus(s.id, 'accepted');
      if (mounted) showSnack(context, trf('"{0}" guardado en Reservas 📅', [s.name]));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    }
  }

  Future<void> _wantToGo(Suggestion s, List<Restaurant> mine) async {
    try {
      final existing = _existing(s, mine);
      if (existing != null) {
        await Db.setWantToGo(existing.id, true);
      } else {
        await Db.addMyRestaurant(s.toDraft(), visited: false);
      }
      await VisitImport.setStatus(s.id, 'wantToGo');
      if (mounted) showSnack(context, trf('"{0}" guardado en Quiero ir 🔖', [s.name]));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Precarga de visitas')),
        actions: [
          IconButton(
            tooltip: _byCity ? tr('Ver en una lista') : tr('Agrupar por ciudad'),
            icon: Icon(_byCity ? Icons.view_list_rounded : Icons.location_city_rounded),
            onPressed: () => setState(() => _byCity = !_byCity),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy == null ? _import : null,
        icon: const Icon(Icons.upload_file_rounded),
        label: Text(tr('Importar archivo')),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _mine,
        builder: (context, mineSnap) => StreamBuilder<List<Suggestion>>(
          stream: _items,
          builder: (context, snap) {
            final items = snap.data ?? const <Suggestion>[];
            final mine = mineSnap.data ?? const <Restaurant>[];
            List<Suggestion> of(String k) => items.where((s) => s.kind == k).toList();
            final groups = [
              ('fui', '✅ Fuiste · reservas confirmadas'),
              ('cancelada', '❌ Reservas canceladas'),
              ('proxima', '📅 Próximas reservas'),
              ('ubicacion', '📍 En tu cronología · revísalos'),
            ];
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
                Card(
                  color: AppColors.peachSoft,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      items.isEmpty
                          ? tr('Importa el archivo de reservas que te preparó Claude o tu cronología de '
                              'Google Maps (Android: Ajustes → Ubicación → Servicios de ubicación → '
                              'Cronología → Exportar). La cronología se procesa en tu móvil.')
                          : tr('Nada pasa a tu app hasta que lo revisas. Si fuiste, lo valoras y se guarda '
                              'en Visitados con su fecha; si no, descártalo o guárdalo en Quiero ir.'),
                    ),
                  ),
                ),
                for (final (k, title) in groups)
                  if (of(k).isNotEmpty) ...[
                    SectionTitle('$title (${of(k).length})'),
                    if (_byCity && of(k).length > 5)
                      ..._byCityTiles(k, _sorted(k, of(k)), mine)
                    else
                      ..._cards(k, _sorted(k, of(k)), mine),
                  ],
                if (items.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tr('Solo tú ves esta sección.'),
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
    final hint = switch (s.kind) {
      'fui' => 'Has ido: la reserva estaba confirmada. Valóralo.',
      'cancelada' => 'Cancelaste la reserva. ¿Lo quieres visitar?',
      'proxima' => 'Tienes reserva. Guárdala y te preguntaremos después si fuiste.',
      _ => 'Aparece en tu cronología. Revísalo.',
    };
    final already = _existing(s, mine) != null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            if (when.isNotEmpty) Text(when, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (s.address.isNotEmpty) Text(s.address, style: TextStyle(color: outline, fontSize: 13)),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.edit_outlined, size: 16),
                label: Text(s.cuisine.isEmpty ? tr('Añadir tipo de cocina') : trf('Cocina: {0}', [s.cuisine]),
                    style: const TextStyle(fontSize: 12)),
                onPressed: () => _editCuisine(s),
              ),
            ),
            Text(hint,
                style: TextStyle(color: AppColors.aubergineSoft, fontSize: 13, fontWeight: FontWeight.w600)),
            if (s.note.isNotEmpty) Text(s.note, style: TextStyle(color: outline, fontSize: 13)),
            if (already)
              Text(tr('Ya lo tienes en tus sitios: se sumará la visita.'),
                  style: TextStyle(color: outline, fontSize: 12)),
            if (s.alternatives.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(tr('¿O era otro de al lado?'), style: TextStyle(color: outline, fontSize: 12)),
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
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 6,
              children: [
                TextButton(
                  onPressed: () => VisitImport.setStatus(s.id, 'rejected'),
                  child: Text(s.kind == 'fui' || s.kind == 'ubicacion' ? tr('No fui') : tr('Descartar')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _wantToGo(s, mine),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: Text(tr('Quiero ir')),
                ),
                if (s.kind == 'proxima')
                  FilledButton.icon(
                    onPressed: () => _reserve(s),
                    icon: const Icon(Icons.event_available_rounded, size: 18),
                    label: Text(tr('Guardar reserva')),
                  ),
                if (s.kind != 'proxima')
                  FilledButton.icon(
                    onPressed: () => _went(s, mine),
                    icon: const Icon(Icons.star_rounded, size: 18),
                    label: Text(tr('Fui: valorar')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

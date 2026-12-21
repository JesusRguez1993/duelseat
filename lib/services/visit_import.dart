import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../logic/recommend.dart' show distanceKm;
import '../models/restaurant.dart';
import 'catalog_service.dart';
import 'db.dart';
import 'places_service.dart';

/// Visita por confirmar: viene de una reserva (segura) o de la cronología de Google Maps (posible).
class Suggestion {
  final String id;
  final String name;
  final String source; // 'reserva' | 'ubicacion'

  /// 'fui' (reserva confirmada ya pasada), 'cancelada', 'proxima' o 'ubicacion'.
  final String kind;
  final List<DateTime> dates;
  final String time;
  final int people;
  final String note;
  final String placeId;
  final String address;
  final String cuisine;
  final String zone;
  final String phone;
  final String website;
  final double? lat;
  final double? lng;
  final List<Map<String, dynamic>> alternatives;
  final String status; // 'pending' | 'accepted' | 'rejected'

  const Suggestion({
    required this.id,
    required this.name,
    required this.source,
    this.kind = 'fui',
    required this.dates,
    this.time = '',
    this.people = 0,
    this.note = '',
    this.placeId = '',
    this.address = '',
    this.cuisine = '',
    this.zone = '',
    this.phone = '',
    this.website = '',
    this.lat,
    this.lng,
    this.alternatives = const [],
    this.status = 'pending',
  });

  bool get sure => kind == 'fui';

  factory Suggestion.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return Suggestion(
      id: d.id,
      name: (m['name'] ?? '').toString(),
      source: (m['source'] ?? 'reserva').toString(),
      kind: (m['kind'] ?? ((m['source'] ?? '') == 'ubicacion' ? 'ubicacion' : 'fui')).toString(),
      dates: [for (final t in (m['dates'] as List? ?? const [])) if (t is Timestamp) t.toDate()],
      time: (m['time'] ?? '').toString(),
      people: (m['people'] as num?)?.toInt() ?? 0,
      note: (m['note'] ?? '').toString(),
      placeId: (m['placeId'] ?? '').toString(),
      address: (m['address'] ?? '').toString(),
      cuisine: (m['cuisine'] ?? '').toString(),
      zone: (m['zone'] ?? '').toString(),
      phone: (m['phone'] ?? '').toString(),
      website: (m['website'] ?? '').toString(),
      lat: (m['lat'] as num?)?.toDouble(),
      lng: (m['lng'] as num?)?.toDouble(),
      alternatives: [
        for (final a in (m['alternatives'] as List? ?? const []))
          if (a is Map) Map<String, dynamic>.from(a),
      ],
      status: (m['status'] ?? 'pending').toString(),
    );
  }

  RestaurantDraft toDraft() => RestaurantDraft(
        name: name,
        zone: zone,
        cuisine: cuisine,
        address: address,
        lat: lat,
        lng: lng,
        phone: phone,
        website: website,
        osmId: placeId,
      );
}

class ImportResult {
  final int added;
  final int skipped;
  final String kind;
  const ImportResult(this.added, this.skipped, this.kind);
}

class VisitImport {
  VisitImport._();

  static CollectionReference<Map<String, dynamic>> get _col =>
      Db.userRef(Db.uid).collection('suggestions');

  static Stream<List<Suggestion>> stream() => _col
      .where('status', isEqualTo: 'pending')
      .snapshots()
      .handleError((_) {})
      .map((s) => s.docs.map(Suggestion.fromDoc).toList()
        ..sort((a, b) {
          final da = a.dates.isEmpty ? DateTime(2000) : a.dates.last;
          final db = b.dates.isEmpty ? DateTime(2000) : b.dates.last;
          return db.compareTo(da);
        }));

  /// Cuántos quedan por revisar (una consulta de recuento, sin descargar los sitios).
  static Future<int> pendingCount() async {
    try {
      final r = await _col.where('status', isEqualTo: 'pending').count().get();
      return r.count ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Corrige el tipo de cocina antes de pasarlo a la app.
  static Future<void> setCuisine(String id, String cuisine) =>
      _col.doc(id).update({'cuisine': cuisine});

  static Future<void> setStatus(String id, String status) =>
      _col.doc(id).update({'status': status, 'decidedAt': FieldValue.serverTimestamp()});

  static const _placeKeys = ['name', 'placeId', 'address', 'cuisine', 'zone', 'phone', 'website', 'lat', 'lng'];

  /// Cambia al sitio de al lado. El que había queda entre las opciones para poder volver.
  static Future<void> choose(Suggestion s, Map<String, dynamic> alt) {
    final current = <String, dynamic>{
      'name': s.name, 'placeId': s.placeId, 'address': s.address, 'cuisine': s.cuisine,
      'zone': s.zone, 'phone': s.phone, 'website': s.website,
      if (s.lat != null) 'lat': s.lat,
      if (s.lng != null) 'lng': s.lng,
    };
    return _col.doc(s.id).update({
      for (final k in _placeKeys)
        if (alt.containsKey(k)) k: alt[k],
      'alternatives': [
        current,
        for (final a in s.alternatives)
          if (a['placeId'] != alt['placeId']) a,
      ],
    });
  }

  /// Lee un archivo (reservas de DuelsEat o cronología de Google Maps) y guarda las sugerencias.
  static Future<ImportResult> importBytes(List<int> bytes,
      {void Function(String)? progress}) async {
    final text = utf8.decode(bytes, allowMalformed: true);
    final data = jsonDecode(text);
    final existing = await _col.get();
    final known = {for (final d in existing.docs) d.id: d.data()};
    final docs = <String, Map<String, dynamic>>{};
    String kind;
    if (data is Map && data['type'] == 'duelseat-visits') {
      kind = 'reservas';
      for (final it in (data['items'] as List? ?? const [])) {
        if (it is! Map) continue;
        final dates = <DateTime>[
          for (final d in (it['dates'] as List? ?? [it['date']]))
            if (DateTime.tryParse('$d') != null) DateTime.parse('$d'),
        ];
        if (dates.isEmpty) continue;
        final kind = (it['kind'] ?? 'fui').toString();
        final pid = (it['placeId'] ?? '').toString();
        final id = kind == 'ubicacion' && pid.isNotEmpty
            ? 'u_${pid.replaceAll('/', '_')}'
            : 'r_${_slug(it['name'].toString())}_${it['date'] ?? ''}_$kind';
        docs[id] = {
          'name': it['name'],
          'source': kind == 'ubicacion' ? 'ubicacion' : 'reserva',
          'kind': kind,
          'dates': [for (final d in dates) Timestamp.fromDate(d)],
          'time': it['time'] ?? '',
          'people': it['people'] ?? 0,
          'note': it['note'] ?? '',
          'placeId': pid,
          'address': it['address'] ?? '',
          'cuisine': it['cuisine'] ?? '',
          'zone': it['zone'] ?? '',
          'phone': it['phone'] ?? '',
          'website': it['website'] ?? '',
          if (it['lat'] != null) 'lat': it['lat'],
          if (it['lng'] != null) 'lng': it['lng'],
          'alternatives': [
            for (final a in (it['alternatives'] as List? ?? const []))
              if (a is Map) Map<String, dynamic>.from(a),
          ],
        };
      }
    } else {
      kind = 'cronología';
      final visits = _timelineVisits(data);
      progress?.call('Buscando bares y restaurantes en ${visits.length} paradas…');
      final byPlace = <String, Map<String, dynamic>>{};
      var i = 0;
      for (final v in visits) {
        i++;
        if (i % 25 == 0) progress?.call('Revisando paradas: $i de ${visits.length}…');
        final cands = await _placesNear(v.lat, v.lng, v.name);
        if (cands.isEmpty) continue;
        final best = cands.first;
        final key = 'u_${best.osmId.replaceAll('/', '_')}';
        final e = byPlace.putIfAbsent(key, () => {
              ..._placeMap(best),
              'source': 'ubicacion',
              'kind': 'ubicacion',
              'dates': <Timestamp>[],
              'note': '',
              'alternatives': [for (final c in cands.skip(1).take(3)) _placeMap(c)],
            });
        (e['dates'] as List<Timestamp>).add(Timestamp.fromDate(v.start));
      }
      for (final e in byPlace.entries) {
        final n = (e.value['dates'] as List).length;
        e.value['note'] = n == 1
            ? 'Estuviste aquí un rato a la hora de comer o cenar'
            : 'Estuviste aquí $n veces a la hora de comer o cenar';
      }
      docs.addAll(byPlace);
    }
    var added = 0, skipped = 0;
    final entries = docs.entries.toList();
    for (var s = 0; s < entries.length; s += 400) {
      final batch = Db.fs.batch();
      for (final e in entries.skip(s).take(400)) {
        final old = known[e.key];
        if (old != null) {
          // Ya estaba: no se duplica ni se toca lo que contestaste. Si sigue pendiente y
          // cambiaste a un sitio de al lado, el original vuelve a salir entre las opciones.
          skipped++;
          if (old['status'] == 'pending' && old['placeId'] != e.value['placeId']) {
            final options = <Map<String, dynamic>>[
              {for (final k in _placeKeys) if (e.value[k] != null) k: e.value[k]},
              ...(e.value['alternatives'] as List).cast<Map<String, dynamic>>(),
              for (final a in (old['alternatives'] as List? ?? const []))
                if (a is Map) Map<String, dynamic>.from(a),
            ];
            final seen = <String>{old['placeId']?.toString() ?? ''};
            batch.update(_col.doc(e.key), {
              'alternatives': [
                for (final a in options)
                  if (seen.add(a['placeId']?.toString() ?? '')) a,
              ].take(5).toList(),
            });
          }
          continue;
        }
        batch.set(_col.doc(e.key), {
          ...e.value,
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
        });
        added++;
      }
      await batch.commit();
    }
    return ImportResult(added, skipped, kind);
  }

  static Map<String, dynamic> _placeMap(PlaceResult p) => {
        'name': p.name,
        'placeId': p.osmId,
        'address': p.address,
        'cuisine': p.cuisine,
        'zone': p.zone,
        'phone': p.phone,
        'website': p.website,
        'lat': p.lat,
        'lng': p.lng,
      };

  static String _slug(String s) =>
      CatalogService.normalize(s).replaceAll(' ', '-').padRight(1, 'x');

  static Future<List<PlaceResult>> _placesNear(double lat, double lng, String name) async {
    final all = await CatalogService.around(lat, lng, rings: 1) ?? const <PlaceResult>[];
    final near = [
      for (final p in all)
        if (distanceKm(lat, lng, p.lat, p.lng) < 0.04) p,
    ]..sort((a, b) => distanceKm(lat, lng, a.lat, a.lng).compareTo(distanceKm(lat, lng, b.lat, b.lng)));
    if (name.isNotEmpty) {
      final n = CatalogService.normalize(name);
      final i = near.indexWhere((p) {
        final pn = CatalogService.normalize(p.name);
        return pn.contains(n) || n.contains(pn);
      });
      if (i > 0) near.insert(0, near.removeAt(i));
    }
    return near;
  }

  /// Paradas de la cronología que parecen una comida o una cena.
  static List<_Visit> _timelineVisits(Object? data) {
    final out = <_Visit>[];
    void add(double? lat, double? lng, DateTime? a, DateTime? b, String name, String type) {
      if (lat == null || lng == null || a == null || b == null) return;
      if (type.contains('HOME') || type.contains('WORK')) return;
      final mins = b.difference(a).inMinutes;
      if (mins < 40 || mins > 240) return;
      final l = a.toLocal();
      final h = l.hour + l.minute / 60;
      final meal = (h >= 12.5 && h <= 16.5) || h >= 20 || h <= 1;
      if (!meal) return;
      out.add(_Visit(lat, lng, l, name));
    }

    // Formato nuevo (exportado desde el móvil): semanticSegments.
    if (data is Map && data['semanticSegments'] is List) {
      for (final s in data['semanticSegments'] as List) {
        if (s is! Map || s['visit'] is! Map) continue;
        final top = (s['visit'] as Map)['topCandidate'];
        if (top is! Map) continue;
        final ll = ((top['placeLocation'] as Map?)?['latLng'] ?? '').toString();
        final m = RegExp(r'(-?\d+\.\d+)°?,\s*(-?\d+\.\d+)').firstMatch(ll);
        add(m == null ? null : double.parse(m.group(1)!), m == null ? null : double.parse(m.group(2)!),
            DateTime.tryParse('${s['startTime']}'), DateTime.tryParse('${s['endTime']}'), '',
            '${top['semanticType'] ?? ''}');
      }
    }
    // Formato de iPhone (lista) y formato antiguo de Takeout (timelineObjects).
    final list = data is List ? data : (data is Map ? data['timelineObjects'] : null);
    if (list is List) {
      for (final o in list) {
        if (o is! Map) continue;
        if (o['placeVisit'] is Map) {
          final pv = o['placeVisit'] as Map;
          final loc = (pv['location'] as Map?) ?? const {};
          final dur = (pv['duration'] as Map?) ?? const {};
          add((loc['latitudeE7'] as num?)?.toDouble().let((v) => v / 1e7),
              (loc['longitudeE7'] as num?)?.toDouble().let((v) => v / 1e7),
              DateTime.tryParse('${dur['startTimestamp']}'), DateTime.tryParse('${dur['endTimestamp']}'),
              '${loc['name'] ?? ''}', '${loc['semanticType'] ?? ''}');
        } else if (o['visit'] is Map) {
          final top = (o['visit'] as Map)['topCandidate'];
          if (top is! Map) continue;
          final m = RegExp(r'geo:(-?\d+\.\d+),(-?\d+\.\d+)').firstMatch('${top['placeLocation'] ?? ''}');
          add(m == null ? null : double.parse(m.group(1)!), m == null ? null : double.parse(m.group(2)!),
              DateTime.tryParse('${o['startTime']}'), DateTime.tryParse('${o['endTime']}'), '',
              '${top['semanticType'] ?? ''}');
        }
      }
    }
    return out;
  }
}

class _Visit {
  final double lat;
  final double lng;
  final DateTime start;
  final String name;
  _Visit(this.lat, this.lng, this.start, this.name);
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

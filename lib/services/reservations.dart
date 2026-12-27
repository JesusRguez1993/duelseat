import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/restaurant.dart';
import 'catalog_service.dart';
import 'db.dart';

/// Una reserva tuya. Vive en users/{uid}/reservations y solo la ves tú.
/// status: 'upcoming' (pendiente), 'went' (fuiste y valoraste), 'noshow' (no fuiste)
/// o 'cancelled' (la anulaste antes).
class Reservation {
  final String id;
  final String name;
  final DateTime at;
  final int people;
  final String notes;
  final String address;
  final String zone;
  final String cuisine;
  final String phone;
  final String website;
  final String placeId;
  final double? lat;
  final double? lng;
  final String status;
  final String source; // 'manual', 'ics', 'file' o 'preload'
  final String restaurantId;

  /// Amigos con los que vas (solo lo ves tú; sirve para "sitios en los que habéis estado juntos").
  final List<String> withIds;

  const Reservation({
    this.id = '',
    required this.name,
    required this.at,
    this.people = 0,
    this.notes = '',
    this.address = '',
    this.zone = '',
    this.cuisine = '',
    this.phone = '',
    this.website = '',
    this.placeId = '',
    this.lat,
    this.lng,
    this.status = 'upcoming',
    this.source = 'manual',
    this.restaurantId = '',
    this.withIds = const [],
  });

  /// Pasada la hora (más 90 minutos de comida) y sin contestar: toca preguntar si fuiste.
  bool get due => status == 'upcoming' && DateTime.now().isAfter(at.add(const Duration(minutes: 90)));
  bool get upcoming => status == 'upcoming' && !due;

  factory Reservation.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    double? n(Object? v) => v is num ? v.toDouble() : null;
    String s(String k) => (m[k] ?? '').toString();
    return Reservation(
      id: d.id,
      name: s('name'),
      at: (m['at'] as Timestamp?)?.toDate() ?? DateTime.now(),
      people: (m['people'] as num?)?.toInt() ?? 0,
      notes: s('notes'),
      address: s('address'),
      zone: s('zone'),
      cuisine: s('cuisine'),
      phone: s('phone'),
      website: s('website'),
      placeId: s('placeId'),
      lat: n(m['lat']),
      lng: n(m['lng']),
      status: m['status']?.toString() ?? 'upcoming',
      source: m['source']?.toString() ?? 'manual',
      restaurantId: s('restaurantId'),
      withIds: List<String>.from((m['with'] as List?) ?? const []),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'at': Timestamp.fromDate(at),
        'people': people,
        'notes': notes,
        'address': address,
        'zone': zone,
        'cuisine': cuisine,
        'phone': phone,
        'website': website,
        'placeId': placeId,
        'lat': lat,
        'lng': lng,
        'source': source,
        'with': withIds,
      };

  Reservation copyWith({DateTime? at, int? people, String? notes, List<String>? withIds}) => Reservation(
        id: id, name: name, at: at ?? this.at, people: people ?? this.people,
        notes: notes ?? this.notes, address: address, zone: zone, cuisine: cuisine, phone: phone,
        website: website, placeId: placeId, lat: lat, lng: lng, status: status, source: source,
        restaurantId: restaurantId, withIds: withIds ?? this.withIds,
      );

  RestaurantDraft toDraft() => RestaurantDraft(
        name: name, zone: zone, cuisine: cuisine, address: address, lat: lat, lng: lng,
        phone: phone, website: website, osmId: placeId,
      );

  /// Id estable: volver a importar la misma reserva la actualiza en vez de duplicarla.
  String get stableId {
    final slug = CatalogService.normalize(name).replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    String two(int v) => v.toString().padLeft(2, '0');
    final cut = slug.length > 40 ? slug.substring(0, 40) : slug;
    return '${cut}_${at.year}${two(at.month)}${two(at.day)}_${two(at.hour)}${two(at.minute)}';
  }

  /// Enlace para añadirla a Google Calendar (sin permisos ni APIs: abre su formulario).
  Uri get googleCalendarUrl {
    String f(DateTime d) {
      final u = d.toUtc();
      String two(int v) => v.toString().padLeft(2, '0');
      return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}00Z';
    }

    return Uri.https('calendar.google.com', '/calendar/render', {
      'action': 'TEMPLATE',
      'text': 'Reserva en $name',
      'dates': '${f(at)}/${f(at.add(const Duration(hours: 2)))}',
      'details': [if (people > 0) '$people personas', if (notes.isNotEmpty) notes, 'Guardada en DuelsEat']
          .join('\n'),
      if (address.isNotEmpty) 'location': address,
    });
  }
}

class ImportedReservations {
  final int added;
  final int updated;
  final int skipped;
  const ImportedReservations(this.added, this.updated, this.skipped);
}

class Reservations {
  Reservations._();

  static CollectionReference<Map<String, dynamic>> get _col =>
      Db.userRef(Db.uid).collection('reservations');

  static Stream<List<Reservation>> stream() => _col
      .orderBy('at')
      .snapshots()
      .map((s) => s.docs.map(Reservation.fromDoc).toList())
      .handleError((_) {});

  /// Busca el sitio en "Mis sitios" (por id del catálogo o por nombre).
  static Future<Restaurant?> _findMine(Reservation r) async {
    final mine = await Db.userRef(Db.uid).collection('restaurants').get();
    final key = CatalogService.normalize(r.name);
    for (final d in mine.docs) {
      final x = Restaurant.fromDoc(d);
      if (x.id == r.restaurantId) return x;
      if ((r.placeId.isNotEmpty && x.osmId == r.placeId) || CatalogService.normalize(x.name) == key) {
        return x;
      }
    }
    return null;
  }

  /// Guarda una reserva. Si el sitio no está en "Mis sitios", lo añade a "Quiero ir".
  /// Devuelve true si era nueva.
  static Future<bool> save(Reservation r) async {
    var restaurantId = r.restaurantId;
    if (restaurantId.isEmpty) {
      final mine = await _findMine(r);
      restaurantId = mine?.id ?? await Db.addMyRestaurant(r.toDraft(), visited: false);
    }
    final id = r.id.isNotEmpty ? r.id : r.stableId;
    final ref = _col.doc(id);
    final old = await ref.get();
    await ref.set({
      ...r.toMap(),
      'restaurantId': restaurantId,
      // Al reimportar no se pisa lo que ya contestaste (fui / no fui).
      if (!old.exists) ...{'status': 'upcoming', 'createdAt': FieldValue.serverTimestamp()},
    }, SetOptions(merge: true));
    return !old.exists;
  }

  static Future<void> setStatus(Reservation r, String status) =>
      _col.doc(r.id).update({'status': status, 'answeredAt': FieldValue.serverTimestamp()});

  static Future<void> delete(Reservation r) => _col.doc(r.id).delete();

  /// Fuiste: suma la visita con la fecha de la reserva y guarda tu valoración.
  static Future<void> went(Reservation r, Map<String, double?> scores) async {
    var mine = await _findMine(r);
    if (mine == null) {
      final id = await Db.addMyRestaurant(r.toDraft(), visited: false);
      mine = Restaurant(id: id, name: r.name);
    }
    final day = DateTime(r.at.year, r.at.month, r.at.day);
    final already = mine.visitDates.any((v) => v.year == day.year && v.month == day.month && v.day == day.day);
    if (already) {
      await Db.saveMyRating(mine, scores, date: r.at);
    } else {
      await Db.addVisit(mine, r.at, scores: scores);
    }
    await _col.doc(r.id).update({
      'status': 'went',
      'restaurantId': mine.id,
      'answeredAt': FieldValue.serverTimestamp(),
    });
  }

  /// No fuiste: queda marcada y, si quieres, el sitio sigue en "Quiero ir".
  static Future<void> noShow(Reservation r, {required bool keepWantToGo}) async {
    await setStatus(r, 'noshow');
    final mine = await _findMine(r);
    if (mine != null && !mine.visited) await Db.setWantToGo(mine.id, keepWantToGo);
  }

  // ------------------------------------------------------------- Importar

  /// Lee un archivo de calendario (.ics) o un JSON (formato DuelsEat o la precarga).
  static Future<ImportedReservations> importBytes(List<int> bytes, {String fileName = ''}) async {
    final text = utf8.decode(bytes, allowMalformed: true);
    final list = text.contains('BEGIN:VEVENT') ? parseIcs(text) : parseJson(text);
    var added = 0, updated = 0, skipped = 0;
    for (final r in list) {
      if (r.name.trim().isEmpty) {
        skipped++;
        continue;
      }
      (await save(r)) ? added++ : updated++;
    }
    return ImportedReservations(added, updated, skipped);
  }

  /// JSON: {"reservations": [...]}, una lista, o la precarga (solo los "proxima").
  static List<Reservation> parseJson(String text) {
    final data = jsonDecode(text);
    final raw = data is List
        ? data
        : (data is Map ? (data['reservations'] ?? data['items'] ?? const []) : const []) as List;
    final out = <Reservation>[];
    for (final e in raw) {
      if (e is! Map) continue;
      final kind = e['kind']?.toString();
      if (kind != null && kind != 'proxima' && kind != 'reserva') continue;
      DateTime? at = DateTime.tryParse('${e['at'] ?? ''}')?.toLocal();
      if (at == null) {
        final d = DateTime.tryParse('${e['date'] ?? ''}');
        if (d == null) continue;
        final t = RegExp(r'(\d{1,2}):(\d{2})').firstMatch('${e['time'] ?? ''}');
        at = DateTime(d.year, d.month, d.day, t == null ? 21 : int.parse(t[1]!), t == null ? 0 : int.parse(t[2]!));
      }
      double? n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
      String s(String k) => (e[k] ?? '').toString();
      out.add(Reservation(
        name: s('name'),
        at: at,
        people: (e['people'] is num) ? (e['people'] as num).toInt() : int.tryParse(s('people')) ?? 0,
        notes: s('notes').isNotEmpty ? s('notes') : s('note'),
        address: s('address'),
        zone: s('zone'),
        cuisine: s('cuisine'),
        phone: s('phone'),
        website: s('website'),
        placeId: s('placeId'),
        lat: n(e['lat']),
        lng: n(e['lng']),
        source: 'file',
      ));
    }
    return out;
  }

  /// Calendario (.ics): el que exporta Google Calendar o el que adjuntan TheFork,
  /// CoverManager y otros en el correo de confirmación ("Añadir al calendario").
  static List<Reservation> parseIcs(String text) {
    // Las líneas largas continúan en la siguiente si empieza por espacio.
    final lines = text.replaceAll('\r\n', '\n').replaceAll(RegExp(r'\n[ \t]'), '').split('\n');
    final out = <Reservation>[];
    Map<String, String>? ev;
    for (final line in lines) {
      if (line.startsWith('BEGIN:VEVENT')) {
        ev = {};
      } else if (line.startsWith('END:VEVENT')) {
        final r = _fromEvent(ev ?? {});
        if (r != null) out.add(r);
        ev = null;
      } else if (ev != null) {
        final i = line.indexOf(':');
        if (i <= 0) continue;
        final head = line.substring(0, i);
        final key = head.split(';').first.toUpperCase();
        // Para DTSTART guardamos también si venía en UTC o con TZID.
        ev[key] = line.substring(i + 1);
        if (key == 'DTSTART') ev['DTSTART_HEAD'] = head;
      }
    }
    return out;
  }

  static String _unescape(String v) =>
      v.replaceAll(r'\n', ' ').replaceAll(r'\N', ' ').replaceAll(r'\,', ',').replaceAll(r'\;', ';').trim();

  static Reservation? _fromEvent(Map<String, String> e) {
    final start = e['DTSTART'];
    if (start == null) return null;
    final m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})?)?(Z)?').firstMatch(start.trim());
    if (m == null) return null;
    int g(int i, [int def = 0]) => m[i] == null ? def : int.parse(m[i]!);
    var at = m[7] == 'Z'
        ? DateTime.utc(g(1), g(2), g(3), g(4), g(5)).toLocal()
        : DateTime(g(1), g(2), g(3), m[4] == null ? 21 : g(4), g(5));
    if (m[4] == null) at = DateTime(at.year, at.month, at.day, 21);
    var name = _unescape(e['SUMMARY'] ?? '');
    // "Reserva en X", "Tu reserva en X para 2", "Reservation at X"...
    name = name
        .replaceFirst(RegExp(r'^(tu |su )?(reserva|reservation|booking|mesa)( confirmada)?( en| at| in| @|:)?\s*',
            caseSensitive: false), '')
        .replaceFirst(RegExp(r'\s*(para|for)\s+\d+\s*(personas|people|pax|comensales)?\s*$', caseSensitive: false), '')
        .trim();
    final desc = _unescape(e['DESCRIPTION'] ?? '');
    final pm = RegExp(r'(\d{1,2})\s*(personas|comensales|people|pax|guests)', caseSensitive: false)
        .firstMatch('${e['SUMMARY'] ?? ''} $desc');
    double? lat, lng;
    final geo = e['GEO']?.split(';');
    if (geo != null && geo.length == 2) {
      lat = double.tryParse(geo[0]);
      lng = double.tryParse(geo[1]);
    }
    return Reservation(
      name: name.isEmpty ? _unescape(e['LOCATION'] ?? '').split(',').first : name,
      at: at,
      people: pm == null ? 0 : int.parse(pm[1]!),
      notes: desc.length > 200 ? '${desc.substring(0, 200)}…' : desc,
      address: _unescape(e['LOCATION'] ?? ''),
      lat: lat,
      lng: lng,
      source: 'ics',
    );
  }
}

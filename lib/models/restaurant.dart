import 'package:cloud_firestore/cloud_firestore.dart';

import '../logic/stats.dart';
import '../l10n/i18n.dart';

DateTime? tsToDate(Object? v) => v is Timestamp ? v.toDate() : null;

String _s(Object? v) => (v ?? '').toString();
/// Número desde Firestore. Acepta también texto ("37.25"), que dejaban algunas importaciones,
/// y descarta 0 (coordenada vacía).
double? _d(Object? v) {
  final n = v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim().replaceAll(',', '.')) : null);
  return n == null || n == 0 || n.isNaN ? null : n;
}

/// Restaurante: en tus listas personales, en una lista compartida o propuesto en un duelo.
class Restaurant {
  final String id;
  final String name;

  /// Barrio o zona (texto corto).
  final String zone;
  final String cuisine;
  final String notes;

  /// Dirección completa, coordenadas y contacto (vienen del buscador o a mano).
  final String address;
  final double? lat;
  final double? lng;
  final String phone;
  final String website;
  final String email;
  final String osmId;

  /// 'pending' o 'visited' (se mantiene para listas, duelos y métricas).
  final String status;

  /// Personales: lo quieres visitar (independiente de si ya has ido).
  final bool wantToGo;

  /// Personales: marcado como favorito (tras valorarlo).
  final bool favorite;

  /// Personales: fechas de cada visita.
  final List<DateTime> visitDates;

  /// Tu valoración (solo en listas personales). null = No aplica.
  final Map<String, double?> scores;
  final DateTime? visitedAt;
  final DateTime? createdAt;

  /// Personales: historial de valoraciones (una por visita valorada).
  final List<RatingEntry> history;

  /// Duelos y listas: 'idea' (propuesto), 'booked' (reservado) o 'visited' (ya fuimos).
  final String plan;

  /// Duelos y listas: fecha de la reserva, si la apuntaron.
  final DateTime? bookedFor;

  /// En listas compartidas y duelos: quién lo añadió / propuso.
  final String? proposedBy;

  /// En listas compartidas y duelos: quién lo ha valorado ya.
  final List<String> ratedBy;

  /// Personales: ids de sitios que el usuario dijo que NO son el mismo (revisión de repetidos).
  final List<String> notSameAs;

  /// Listas compartidas: quién ha ido (cada uno marca lo suyo).
  final List<String> visitedBy;

  /// Listas compartidas: quién lo tiene como "quiero ir".
  final List<String> wantBy;

  const Restaurant({
    required this.id,
    required this.name,
    this.zone = '',
    this.cuisine = '',
    this.notes = '',
    this.address = '',
    this.lat,
    this.lng,
    this.phone = '',
    this.website = '',
    this.email = '',
    this.osmId = '',
    this.status = 'pending',
    this.wantToGo = false,
    this.favorite = false,
    this.visitDates = const [],
    this.scores = const {},
    this.visitedAt,
    this.createdAt,
    this.history = const [],
    this.plan = 'idea',
    this.bookedFor,
    this.proposedBy,
    this.ratedBy = const [],
    this.notSameAs = const [],
    this.visitedBy = const [],
    this.wantBy = const [],
  });

  /// Listas: quién ha ido (lo marcado, más quien lo ha valorado).
  Set<String> get wentBy => {...visitedBy, ...ratedBy};

  bool get visited => status == 'visited' || visitDates.isNotEmpty;

  /// Número de visitas (los visitados de antes cuentan como una).
  int get visitCount => visitDates.isNotEmpty ? visitDates.length : (visited ? 1 : 0);

  /// Fecha de la última visita.
  DateTime? get lastVisit {
    if (visitDates.isEmpty) return visitedAt;
    return visitDates.reduce((a, b) => a.isAfter(b) ? a : b);
  }
  bool get hasLocation => lat != null && lng != null;

  /// Valoraciones en el tiempo (la más antigua primero). Si es de antes del
  /// historial, se toma la nota actual en la última visita.
  List<RatingEntry> get timeline {
    if (history.isNotEmpty) {
      // Una por fecha de visita: la última que se guardó para ese día.
      final byDay = <String, RatingEntry>{};
      for (final e in history) {
        byDay['${e.date.year}-${e.date.month}-${e.date.day}'] = e;
      }
      return byDay.values.toList()..sort((a, b) => a.date.compareTo(b.date));
    }
    if (scores.isEmpty || lastVisit == null) return const [];
    return [RatingEntry(date: lastVisit!, scores: scores)];
  }

  double? get average => averageOf(scores.values);

  String get subtitle =>
      [zone, tr(cuisine)].where((s) => s.trim().isNotEmpty).join(' · ');

  factory Restaurant.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    final status = (m['status'] ?? 'pending').toString();
    final visits = ((m['visits'] as List?) ?? const [])
        .map(tsToDate)
        .whereType<DateTime>()
        .toList();
    return Restaurant(
      id: d.id,
      wantToGo: m['wantToGo'] is bool ? m['wantToGo'] as bool : status != 'visited',
      favorite: m['favorite'] == true,
      visitDates: visits,
      name: _s(m['name']),
      zone: _s(m['zone']),
      cuisine: _s(m['cuisine']),
      notes: _s(m['notes']),
      address: _s(m['address']),
      lat: _d(m['lat']),
      lng: _d(m['lng']),
      phone: _s(m['phone']),
      website: _s(m['website']),
      email: _s(m['email']),
      osmId: _s(m['osmId']),
      status: status,
      scores: parseScores(m['scores']),
      visitedAt: tsToDate(m['visitedAt']),
      createdAt: tsToDate(m['createdAt']),
      history: ((m['history'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => RatingEntry.fromMap(Map<String, dynamic>.from(e)))
          .whereType<RatingEntry>()
          .toList(),
      plan: m['plan'] is String
          ? m['plan'] as String
          : (status == 'visited' ? 'visited' : 'idea'),
      bookedFor: tsToDate(m['bookedFor']),
      proposedBy: m['proposedBy'] as String?,
      ratedBy: List<String>.from((m['ratedBy'] as List?) ?? const []),
      notSameAs: List<String>.from((m['notSameAs'] as List?) ?? const []),
      visitedBy: List<String>.from((m['visitedBy'] as List?) ?? const []),
      wantBy: List<String>.from((m['wantBy'] as List?) ?? const []),
    );
  }
}

/// Una valoración guardada en una visita concreta.
class RatingEntry {
  final DateTime date;
  final Map<String, double?> scores;
  const RatingEntry({required this.date, required this.scores});

  double? get average => averageOf(scores.values);

  static RatingEntry? fromMap(Map<String, dynamic> m) {
    final d = tsToDate(m['date']);
    if (d == null) return null;
    return RatingEntry(date: d, scores: parseScores(m['scores']));
  }

  Map<String, dynamic> toMap() => {'date': Timestamp.fromDate(date), 'scores': scores};
}

/// Datos que rellena el formulario de restaurante.
class RestaurantDraft {
  final String name;
  final String zone;
  final String cuisine;
  final String notes;
  final String address;
  final double? lat;
  final double? lng;
  final String phone;
  final String website;
  final String email;
  final String osmId;
  final DateTime? visitedAt;

  /// Solo duelos y listas: 'idea', 'booked' o 'visited' (null = no aplica).
  final String? plan;

  /// Solo duelos y listas: fecha de la reserva (opcional).
  final DateTime? bookedFor;

  const RestaurantDraft({
    required this.name,
    this.zone = '',
    this.cuisine = '',
    this.notes = '',
    this.address = '',
    this.lat,
    this.lng,
    this.phone = '',
    this.website = '',
    this.email = '',
    this.osmId = '',
    this.visitedAt,
    this.plan,
    this.bookedFor,
  });

  /// El mismo sitio desde un resultado de búsqueda del catálogo.
  factory RestaurantDraft.fromPlace(dynamic p) => RestaurantDraft(
        name: p.name as String,
        zone: p.zone as String,
        cuisine: p.cuisine as String,
        address: p.address as String,
        lat: p.lat as double,
        lng: p.lng as double,
        phone: p.phone as String,
        website: p.website as String,
        osmId: p.osmId as String,
      );

  RestaurantDraft copyWith({DateTime? visitedAt, String? cuisine, String? notes}) => RestaurantDraft(
        name: name, zone: zone, cuisine: cuisine ?? this.cuisine, notes: notes ?? this.notes,
        address: address, lat: lat, lng: lng, phone: phone, website: website, email: email,
        osmId: osmId, visitedAt: visitedAt ?? this.visitedAt, plan: plan, bookedFor: bookedFor,
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'zone': zone,
        'cuisine': cuisine,
        'notes': notes,
        'address': address,
        'lat': lat,
        'lng': lng,
        'phone': phone,
        'website': website,
        'email': email,
        'osmId': osmId,
        if (visitedAt != null) 'visitedAt': Timestamp.fromDate(visitedAt!),
        if (plan != null) ...{
          'plan': plan,
          'status': plan == 'visited' ? 'visited' : 'pending',
          'bookedFor': plan == 'booked' && bookedFor != null
              ? Timestamp.fromDate(bookedFor!)
              : null,
          if (plan != 'visited') 'visitedAt': null,
        },
      };
}

/// Valoración de un miembro a un restaurante de una lista o duelo.
class Rating {
  final String restaurantId;
  final String uid;
  final Map<String, double?> scores;

  const Rating({
    required this.restaurantId,
    required this.uid,
    required this.scores,
  });

  double? get average => averageOf(scores.values);

  factory Rating.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return Rating(
      restaurantId: (m['restaurantId'] ?? '').toString(),
      uid: (m['uid'] ?? '').toString(),
      scores: parseScores(m['scores']),
    );
  }
}

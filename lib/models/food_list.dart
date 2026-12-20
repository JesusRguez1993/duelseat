import 'package:cloud_firestore/cloud_firestore.dart';

import 'category.dart';
import 'restaurant.dart';

/// Lista compartida (`type == 'shared'`) o duelo (`type == 'duel'`).
class FoodList {
  final String id;
  final String type;
  final String name;
  final String ownerId;
  final List<String> memberIds;

  /// uid -> alias en el momento de unirse.
  final Map<String, String> members;
  final String inviteCode;
  final DateTime? createdAt;

  // --- Solo duelos ---
  /// 'lobby' (esperando participantes), 'active' o 'finished'.
  final String status;

  /// 'date' (por tiempo) o 'count' (por nº de restaurantes por persona).
  final String endMode;
  final int durationDays;
  final int perPerson;
  final List<RatingCategory> categories;
  final String prize;

  /// 'others' (solo la nota de los demás) o 'all' (incluida la propia).
  final String winBy;
  final DateTime? startedAt;
  final DateTime? endsAt;
  final DateTime? finishedAt;

  /// Amigos invitados que aún no han aceptado (duelos en sala de espera).
  final List<String> invitedIds;

  const FoodList({
    required this.id,
    required this.type,
    required this.name,
    required this.ownerId,
    required this.memberIds,
    required this.members,
    required this.inviteCode,
    this.createdAt,
    this.status = 'lobby',
    this.endMode = 'date',
    this.durationDays = 30,
    this.perPerson = 3,
    this.categories = defaultCategories,
    this.prize = '',
    this.winBy = 'others',
    this.startedAt,
    this.endsAt,
    this.finishedAt,
    this.invitedIds = const [],
  });

  bool get isDuel => type == 'duel';
  bool get isLobby => status == 'lobby';
  bool get isActive => status == 'active';
  bool get isFinished => status == 'finished';

  bool get timeExpired =>
      endMode == 'date' && endsAt != null && !DateTime.now().isBefore(endsAt!);

  String alias(String uid) => members[uid] ?? 'Alguien';

  factory FoodList.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    final rawMembers = (m['members'] as Map?) ?? const {};
    final cats = ((m['categories'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => RatingCategory.fromMap(Map<String, dynamic>.from(e)))
        .toList();
    return FoodList(
      id: d.id,
      type: (m['type'] ?? 'shared').toString(),
      name: (m['name'] ?? '').toString(),
      ownerId: (m['ownerId'] ?? '').toString(),
      memberIds: List<String>.from((m['memberIds'] as List?) ?? const []),
      members: rawMembers.map<String, String>(
          (k, v) => MapEntry(k.toString(), (v ?? '').toString())),
      inviteCode: (m['inviteCode'] ?? '').toString(),
      createdAt: tsToDate(m['createdAt']),
      status: (m['status'] ?? 'lobby').toString(),
      endMode: (m['endMode'] ?? 'date').toString(),
      durationDays: (m['durationDays'] as num?)?.toInt() ?? 30,
      perPerson: (m['perPerson'] as num?)?.toInt() ?? 3,
      categories: cats.isEmpty ? defaultCategories : cats,
      prize: (m['prize'] ?? '').toString(),
      winBy: (m['winBy'] ?? 'others').toString(),
      startedAt: tsToDate(m['startedAt']),
      endsAt: tsToDate(m['endsAt']),
      finishedAt: tsToDate(m['finishedAt']),
      invitedIds: List<String>.from((m['invitedIds'] as List?) ?? const []),
    );
  }
}

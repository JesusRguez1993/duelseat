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

  /// Amigos invitados que aún no han aceptado (duelos en sala de espera, o listas).
  final List<String> invitedIds;

  /// Duelos: quienes se han retirado (o ha expulsado el creador) con el duelo en marcha.
  /// Siguen viendo el duelo, pero ya no tienen que proponer ni puntuar ni compiten.
  final List<String> retiredIds;

  /// Duelos: de los retirados, los que expulsó el creador.
  final List<String> kickedIds;

  /// Duelos: 'auto' (lo cerró el servidor), 'owner' (el creador terminó con lo que había).
  final String closedBy;

  /// Duelo exprés (1 sitio por persona, 4 apartados).
  final bool express;

  /// Listas: miembros que solo pueden ver (no añadir, editar ni borrar).
  final List<String> viewerIds;

  /// Listas: invitados que entrarán solo como lectores.
  final List<String> invitedViewerIds;

  /// Listas: quien entra con el código o el enlace entra como lector.
  final bool joinAsViewer;

  /// Listas: segundo código, el del enlace "solo ver". El de siempre ([inviteCode]) es
  /// para editar. Vacío en listas antiguas hasta que alguien crea el enlace.
  final String viewerCode;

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
    this.retiredIds = const [],
    this.kickedIds = const [],
    this.closedBy = '',
    this.express = false,
    this.viewerIds = const [],
    this.invitedViewerIds = const [],
    this.joinAsViewer = false,
    this.viewerCode = '',
  });

  bool get isDuel => type == 'duel';
  bool get isLobby => status == 'lobby';
  bool get isActive => status == 'active';
  bool get isFinished => status == 'finished';

  bool get timeExpired =>
      endMode == 'date' && endsAt != null && !DateTime.now().isBefore(endsAt!);

  String alias(String uid) => members[uid] ?? 'Alguien';

  /// Participantes que siguen compitiendo (sin los retirados ni expulsados).
  List<String> get activeIds => [for (final u in memberIds) if (!retiredIds.contains(u)) u];

  bool isRetired(String uid) => retiredIds.contains(uid);

  /// En una lista, si esa persona solo puede ver.
  bool isViewer(String uid) => !isDuel && viewerIds.contains(uid);

  /// Si puede añadir o editar sitios.
  bool canEdit(String uid) => memberIds.contains(uid) && !isViewer(uid) && !isRetired(uid);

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
      retiredIds: List<String>.from((m['retiredIds'] as List?) ?? const []),
      kickedIds: List<String>.from((m['kickedIds'] as List?) ?? const []),
      closedBy: (m['closedBy'] ?? '').toString(),
      express: m['express'] == true,
      viewerIds: List<String>.from((m['viewerIds'] as List?) ?? const []),
      invitedViewerIds: List<String>.from((m['invitedViewerIds'] as List?) ?? const []),
      joinAsViewer: m['joinAsViewer'] == true,
      viewerCode: (m['viewerCode'] ?? '').toString(),
    );
  }
}

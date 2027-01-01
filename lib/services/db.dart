import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/category.dart';
import '../models/food_list.dart';
import 'notify.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../l10n/i18n.dart';

class Friendship {
  final String id;
  final String otherUid;
  final String requester;
  final String status;
  final bool incoming;

  const Friendship({
    required this.id,
    required this.otherUid,
    required this.requester,
    required this.status,
    required this.incoming,
  });

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';

  factory Friendship.fromDoc(DocumentSnapshot<Map<String, dynamic>> d, String me) {
    final m = d.data() ?? const <String, dynamic>{};
    final users = List<String>.from((m['users'] as List?) ?? const []);
    final requester = (m['requester'] ?? '').toString();
    return Friendship(
      id: d.id,
      otherUid: users.firstWhere((u) => u != me, orElse: () => ''),
      requester: requester,
      status: (m['status'] ?? 'pending').toString(),
      incoming: requester != me,
    );
  }
}

/// Restaurante pendiente y la lista compartida de la que viene (null = personal).
class PendingPlace {
  final Restaurant restaurant;
  final FoodList? list;
  const PendingPlace(this.restaurant, this.list);
}

class JoinError implements Exception {
  final String message;
  const JoinError(this.message);
  @override
  String toString() => tr(message);
}

class TogetherStats {
  final DateTime? since;
  final int duels;
  final int finishedDuels;
  final int placesTogether;
  const TogetherStats(this.since, this.duels, this.finishedDuels, this.placesTogether);
}

class JoinResult {
  final String listId;
  final String type;
  const JoinResult(this.listId, this.type);
}

/// Acceso a Firestore.
///
/// users/{uid}                          perfil
/// users/{uid}/restaurants/{id}         restaurantes personales (privado)
/// lists/{id}                           lista compartida o duelo
/// lists/{id}/restaurants/{rid}         restaurantes de la lista / propuestas del duelo
/// lists/{id}/ratings/{rid}_{uid}       valoración de cada miembro
/// invites/{code}                       código de invitación -> lista
class Db {
  Db._();

  static FirebaseFirestore get fs => FirebaseFirestore.instance;

  static String get uid => FirebaseAuth.instance.currentUser!.uid;

  // ---------------------------------------------------------------- Perfil

  static DocumentReference<Map<String, dynamic>> userRef(String u) =>
      fs.collection('users').doc(u);

  static Stream<UserProfile?> profileStream(String u) => userRef(u)
      .snapshots()
      .map((d) => d.exists ? UserProfile.fromDoc(d) : null);

  static Future<UserProfile?> getProfile(String u) async {
    final d = await userRef(u).get();
    return d.exists ? UserProfile.fromDoc(d) : null;
  }

  static Future<void> saveProfile(UserProfile p) async {
    // El alias es único: así se puede buscar a alguien por su alias exacto sin poder
    // listar a los demás usuarios. Perfil e índice se escriben juntos (en un lote):
    // si otra persona se queda el alias a la vez, falla todo y no queda repetido.
    final key = aliasKey(p.alias);
    final problem = aliasProblem(p.alias);
    if (problem != null) throw AliasInvalid(problem);
    final aliasRef = fs.collection('aliasIndex').doc(key);
    final idx = await aliasRef.get();
    final owner = idx.data()?['uid'] as String?;
    if (owner != null && owner != p.uid) throw const AliasTaken();
    final before = (await userRef(p.uid).get()).data()?['aliasLower'] as String?;
    final batch = fs.batch();
    batch.set(userRef(p.uid), {...p.toMap(), 'aliasLower': key}, SetOptions(merge: true));
    if (owner == null) batch.set(aliasRef, {'uid': p.uid});
    if (before != null && before.isNotEmpty && before != key) {
      try {
        final old = await fs.collection('aliasIndex').doc(before).get();
        if (old.data()?['uid'] == p.uid) batch.delete(old.reference);
      } catch (_) {}
    }
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      // Si justo otra persona lo ha reservado, el lote entero se rechaza.
      if (e.code == 'permission-denied') {
        final now = await aliasRef.get();
        final o = now.data()?['uid'] as String?;
        if (o != null && o != p.uid) throw const AliasTaken();
      }
      rethrow;
    }
    ProfileCache.invalidate(p.uid);
    await syncEmailIndex();
  }

  /// Alias en minúsculas, sin "@" delante ni barras (vale como id de documento).
  /// Las reglas de Firestore calculan lo mismo (aliasKeyOf), y su lower() solo pasa a
  /// minúsculas las letras sin acento (A-Z): "Å", "Ñ" o "É" se quedan como están. Aquí se
  /// hace igual; si no, un alias como "Mikael Ågren" no se podía guardar.
  static String aliasKey(String alias) => alias
      .replaceAllMapped(RegExp('[A-Z]'), (m) => m[0]!.toLowerCase())
      .trim()
      .replaceFirst(RegExp(r'^@+'), '')
      .replaceAll('/', '_');

  /// Palabras que nadie puede usar como alias (las mismas que en las reglas).
  static const reservedAliases = {
    'duelseat', 'duelseats', 'duelseatapp', 'admin', 'administrador', 'soporte',
    'support', 'ayuda', 'help', 'oficial', 'official', 'staff', 'moderador',
    'moderator', 'equipo', 'team', 'root', 'sistema', 'system',
  };

  /// Por qué no vale un alias (null si vale).
  static String? aliasProblem(String alias) {
    final key = aliasKey(alias);
    if (key.length < 2) return tr('El alias tiene que tener al menos 2 caracteres.');
    if (key.length > 30) return tr('El alias puede tener como máximo 30 caracteres.');
    if (reservedAliases.contains(key)) return tr('Ese alias está reservado. Elige otro.');
    if (key == '..' || RegExp(r'^__.*__$').hasMatch(key)) return tr('Ese alias no vale. Elige otro.');
    return null;
  }

  /// Apunta tu alias en el índice si está libre (perfiles de versiones anteriores).
  /// Perfil e índice van en el mismo lote, como exigen las reglas.
  static Future<void> syncAliasIndex(UserProfile p) async {
    try {
      final key = aliasKey(p.alias);
      if (aliasProblem(p.alias) != null) return;
      final ref = fs.collection('aliasIndex').doc(key);
      final idx = await ref.get();
      final saved = (await userRef(p.uid).get()).data()?['aliasLower'] as String?;
      if (idx.exists) {
        // Ya es tuyo: solo falta apuntarlo en el perfil si no estaba.
        if (idx.data()?['uid'] == p.uid && saved != key) {
          await userRef(p.uid).set({'aliasLower': key}, SetOptions(merge: true));
        }
        return;
      }
      final batch = fs.batch();
      batch.set(ref, {'uid': p.uid});
      if (saved != key) batch.set(userRef(p.uid), {'aliasLower': key}, SetOptions(merge: true));
      await batch.commit();
    } catch (_) {
      // No es crítico: si otro ya tiene ese alias, solo te encontrarán por email
      // (y al editar el perfil tendrás que elegir otro).
    }
  }

  /// Permite que otros te encuentren escribiendo tu email exacto
  /// (el email no se publica en tu perfil).
  static Future<void> syncEmailIndex() async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email?.trim().toLowerCase();
    if (user == null || email == null || email.isEmpty) return;
    try {
      // Solo con el email verificado (lo exigen las reglas): así nadie puede apuntarse
      // con el email de otra persona. Si lo acaba de verificar, se refresca la sesión.
      if (!user.emailVerified) {
        await user.reload();
        final fresh = FirebaseAuth.instance.currentUser;
        if (fresh == null || !fresh.emailVerified) return;
        await fresh.getIdToken(true);
      }
      await fs.collection('emailIndex').doc(email).set({'uid': uid});
    } catch (_) {
      // No es crítico.
    }
  }

  /// Rellena campos de búsqueda en perfiles creados con versiones anteriores.
  static Future<void> ensureSearchFields(UserProfile p) async {
    await syncAliasIndex(p);
    await syncEmailIndex();
  }

  // ------------------------------------------------- Ajustes y admin

  static DocumentReference<Map<String, dynamic>> get _settings =>
      userRef(uid).collection('private').doc('settings');

  /// true = el usuario NO quiere que sus valoraciones cuenten en las medias anónimas.
  /// Apariencia guardada en la cuenta ('system', 'light' o 'dark').
  static Stream<String> themeStream() =>
      _settings.snapshots().map((d) => (d.data()?['theme'] ?? 'system').toString());

  /// Dieta o restricciones (ajustes privados: solo los lee su dueño).
  static Future<List<String>> getDiet() async {
    try {
      final d = await _settings.get();
      return List<String>.from((d.data()?['diet'] as List?) ?? const []);
    } catch (_) {
      return const [];
    }
  }

  static Future<void> setDiet(List<String> v) => _settings.set({'diet': v}, SetOptions(merge: true));

  static Future<void> setTheme(String v) => _settings.set({'theme': v}, SetOptions(merge: true));

  static Stream<bool> statsOptOutStream() =>
      _settings.snapshots().map((d) => d.data()?['statsOptOut'] == true);

  static Future<void> setStatsOptOut(bool value) =>
      _settings.set({'statsOptOut': value}, SetOptions(merge: true));

  // ------------------------------------------------------------ Explorar

  static DocumentReference<Map<String, dynamic>> get _explore =>
      userRef(uid).collection('private').doc('explore');

  /// Sitios del catálogo que no quieres que te recomendemos.
  static Stream<Set<String>> hiddenPlacesStream() => _explore.snapshots().map(
      (d) => {for (final v in (d.data()?['hidden'] as List?) ?? const []) v.toString()});

  static Future<void> hidePlace(String placeId) => _explore.set({
        'hidden': FieldValue.arrayUnion([placeId]),
      }, SetOptions(merge: true));

  /// Deshace "No me interesa".
  static Future<void> unhidePlace(String placeId) => _explore.set({
        'hidden': FieldValue.arrayRemove([placeId]),
      }, SetOptions(merge: true));

  // ------------------------------------------------------------ Ha cerrado

  static String placeKey(String placeId) => placeId.replaceAll('/', '_');

  /// Avisa de que un sitio ha cerrado (un aviso por persona y sitio).
  static Future<void> reportClosed(String placeId, String name) =>
      fs.collection('closureReports').doc('${placeKey(placeId)}__$uid').set({
        'placeId': placeId,
        'uid': uid,
        'name': name,
        'at': FieldValue.serverTimestamp(),
      });

  static Future<void> undoReportClosed(String placeId) =>
      fs.collection('closureReports').doc('${placeKey(placeId)}__$uid').delete();

  static Future<bool> hasReportedClosed(String placeId) async {
    try {
      return (await fs.collection('closureReports').doc('${placeKey(placeId)}__$uid').get()).exists;
    } catch (_) {
      return false;
    }
  }

  /// Estado según la comunidad: null, 'maybe' (2 avisos) o 'closed' (3 o más).
  static Future<String?> placeStatus(String placeId) async {
    try {
      final d = await fs.collection('placeStatus').doc(placeKey(placeId)).get();
      return d.data()?['status'] as String?;
    } catch (_) {
      return null;
    }
  }

  static Future<Set<String>>? _closed;

  /// Sitios cerrados según la comunidad (para no recomendarlos).
  static Future<Set<String>> closedPlaces() => _closed ??= fs
      .collection('placeStatus')
      .where('status', isEqualTo: 'closed')
      .get()
      .then((q) => {for (final d in q.docs) (d.data()['placeId'] ?? '').toString()})
      .catchError((_) => <String>{});

  /// ¿Puede usar la precarga de visitas? (lo concede el proceso diario de métricas).
  static Stream<bool> canPreloadStream() => fs
      .collection('features')
      .doc(uid)
      .snapshots()
      .map((d) => d.exists && d.data()?['preload'] == true)
      .handleError((_) {});

  static Future<bool> isAdmin() async {
    try {
      final d = await fs.collection('admins').doc(uid).get();
      return d.exists;
    } catch (_) {
      return false;
    }
  }

  static Stream<Map<String, dynamic>?> latestStatsStream() => fs
      .collection('stats')
      .doc('latest')
      .snapshots()
      .map((d) => d.data());

  // ------------------------------------------------ Panel de administración

  /// Fichas agregadas por restaurante (solo administradores), ordenadas por [field].
  static Future<List<Map<String, dynamic>>> restaurantPanelTop(String field, {int limit = 50}) async {
    final q = await fs.collection('restaurantPanel').orderBy(field, descending: true).limit(limit).get();
    return [for (final d in q.docs) {...d.data(), 'id': d.id}];
  }

  /// Busca fichas del panel por el principio del nombre (en minúsculas).
  static Future<List<Map<String, dynamic>>> restaurantPanelSearch(String text, {int limit = 30}) async {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return const [];
    final q = await fs
        .collection('restaurantPanel')
        .orderBy('nameLower')
        .startAt([t])
        .endAt(['$t\uf8ff'])
        .limit(limit)
        .get();
    return [for (final d in q.docs) {...d.data(), 'id': d.id}];
  }

  static Future<Map<String, dynamic>?> restaurantPanelDoc(String id) async {
    final d = await fs.collection('restaurantPanel').doc(id).get();
    return d.exists ? {...d.data()!, 'id': d.id} : null;
  }

  /// Sitios con avisos de cierre (lo calcula el proceso diario).
  static Future<List<Map<String, dynamic>>> placeStatusAll() async {
    final q = await fs.collection('placeStatus').limit(200).get();
    return [for (final d in q.docs) {...d.data(), 'id': d.id}];
  }

  /// Histórico diario de métricas (para comparar con días anteriores).
  static Future<List<Map<String, dynamic>>> statsHistory({int days = 60}) async {
    final q = await fs
        .collection('stats')
        .doc('history')
        .collection('days')
        .orderBy(FieldPath.documentId, descending: true)
        .limit(days)
        .get();
    return [for (final d in q.docs.reversed) {...d.data(), 'day': d.id}];
  }

  /// Borra todo lo tuyo (derecho de supresión y requisito de Google Play).
  /// Lo que te identifica se borra ya. Tus sitios, notas y visitas los recoge el proceso
  /// diario (en 24 horas como mucho): si tu email estaba verificado, guarda tus notas y
  /// visitas de forma ANÓNIMA (sin tu cuenta, sin tus textos, solo el mes de cada visita)
  /// para que sigan contando en la Media DuelsEat, y borra todo lo demás.
  static Future<void> deleteMyData() async {
    final me = uid;
    final user = FirebaseAuth.instance.currentUser;
    await fs.collection('deletionRequests').doc(me).set({
      'verified': user?.emailVerified == true,
      'at': FieldValue.serverTimestamp(),
    });
    final friends = await friendshipsQuery().get();
    final refs = <DocumentReference<Map<String, dynamic>>>[
      ...friends.docs.map((d) => d.reference),
    ];
    for (final sub in ['reservations', 'notifications', 'private', 'suggestions']) {
      try {
        final q = await userRef(me).collection(sub).get();
        refs.addAll(q.docs.map((d) => d.reference));
      } catch (_) {}
    }
    // Listas y duelos: las tuyas se borran enteras; de las de otros sales (si se puede).
    // Tus notas en ellas las recoge el proceso diario.
    try {
      final lists = await fs.collection('lists').where('memberIds', arrayContains: me).get();
      for (final d in lists.docs) {
        final l = FoodList.fromDoc(d);
        try {
          if (l.ownerId == me) {
            await deleteList(l);
            continue;
          }
          await leaveList(l.id);
        } catch (_) {}
      }
    } catch (_) {}
    // Alias reservado: se suelta en el mismo lote que el perfil (las reglas solo dejan
    // soltarlo si el perfil desaparece o ya no lo usa).
    DocumentReference<Map<String, dynamic>>? aliasRef;
    try {
      final key = (await userRef(me).get()).data()?['aliasLower'] as String?;
      if (key != null && key.isNotEmpty) {
        final idx = await fs.collection('aliasIndex').doc(key).get();
        if (idx.data()?['uid'] == me) aliasRef = idx.reference;
      }
    } catch (_) {}
    refs.add(_settings);
    final seen = <String>{userRef(me).path, if (aliasRef != null) aliasRef.path};
    await _deleteInChunks([for (final r in refs) if (seen.add(r.path)) r]);
    final last = fs.batch();
    last.delete(userRef(me));
    if (aliasRef != null) last.delete(aliasRef);
    await last.commit();
    final email = FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) {
      try {
        await fs.collection('emailIndex').doc(email).delete();
      } catch (_) {}
    }
  }

  // ---------------------------------------------------------------- Amigos

  static String pairId(String a, String b) =>
      a.compareTo(b) < 0 ? '${a}_$b' : '${b}_$a';

  static Query<Map<String, dynamic>> friendshipsQuery() =>
      fs.collection('friendships').where('users', arrayContains: uid);

  static Stream<List<Friendship>> friendshipsStream() => friendshipsQuery()
      .snapshots()
      .map((s) => s.docs.map((d) => Friendship.fromDoc(d, uid)).toList());

  /// Busca a una persona por su alias exacto o su email completo. Sin sugerencias:
  /// así nadie puede ir viendo quién está en la app.
  static Future<List<UserProfile>> searchUsers(String raw) async {
    final q = raw.trim().toLowerCase();
    if (q.length < 2) return const [];
    final me = uid;
    final isEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(q);
    String? other;
    if (isEmail) {
      other = (await fs.collection('emailIndex').doc(q).get()).data()?['uid'] as String?;
    } else {
      // Tal cual lo escribe (respeta "Å", "Ñ"...) y, si no aparece, todo en minúsculas.
      for (final key in {aliasKey(raw), aliasKey(q)}) {
        other = (await fs.collection('aliasIndex').doc(key).get()).data()?['uid'] as String?;
        if (other != null) break;
      }
    }
    if (other == null || other == me) return const [];
    final p = await getProfile(other);
    return p == null ? const [] : [p];
  }

  static Future<void> sendFriendRequest(String other, {bool viaInvite = false}) async {
    final me = uid;
    if (other == me) return;
    final ref = fs.collection('friendships').doc(pairId(me, other));
    final existing = await ref.get();
    if (existing.exists) {
      final f = Friendship.fromDoc(existing, me);
      // Si el otro ya me la había enviado, la acepto.
      if (f.isPending && f.incoming) await acceptFriend(f.id);
      return;
    }
    final users = [me, other]..sort();
    await ref.set({
      'users': users,
      'requester': me,
      'status': 'pending',
      if (viaInvite) 'via': 'invite',
      'createdAt': FieldValue.serverTimestamp(),
    });
    final a = await Notify.myAlias();
    Notify.send([other], 'friend_request', viaInvite ? '¡Ha venido por tu invitación!' : 'Solicitud de amistad',
        viaInvite ? '$a ha entrado en DuelsEat con tu enlace y quiere ser tu amigo.' : '$a quiere ser tu amigo en DuelsEat.',
        link: 'friends');
  }

  static Future<void> acceptFriend(String id) async {
    await fs.collection('friendships').doc(id).update({
      'status': 'accepted',
      'acceptedAt': FieldValue.serverTimestamp(),
    });
    final other = id.split('_').firstWhere((u) => u != uid, orElse: () => '');
    final a = await Notify.myAlias();
    Notify.send([other], 'friend_accepted', '¡Ya sois amigos!', '$a ha aceptado tu solicitud.',
        link: 'friends');
  }

  /// Lo que habéis hecho juntos un amigo y tú: desde cuándo sois amigos, duelos y sitios
  /// a los que habéis ido juntos (duelos, listas compartidas y reservas con él).
  static Future<TogetherStats> togetherStats(String other) async {
    final me = uid;
    DateTime? since;
    try {
      final f = await fs.collection('friendships').doc(pairId(me, other)).get();
      since = tsToDate(f.data()?['acceptedAt']) ?? tsToDate(f.data()?['createdAt']);
    } catch (_) {}
    var duels = 0, finished = 0;
    final places = <String>{};
    try {
      final lists = (await fs.collection('lists').where('memberIds', arrayContains: me).get())
          .docs
          .map(FoodList.fromDoc)
          .where((l) => l.memberIds.contains(other))
          .toList();
      for (final l in lists) {
        if (l.isDuel) {
          duels++;
          if (l.isFinished) finished++;
        }
      }
      for (final l in lists.take(25)) {
        for (final r in await getListRestaurants(l.id)) {
          final together = l.isDuel
              ? r.plan == 'visited' && !l.isRetired(me) && !l.isRetired(other)
              : r.wentBy.contains(me) && r.wentBy.contains(other);
          if (together) places.add(r.osmId.isNotEmpty ? r.osmId : r.name.toLowerCase());
        }
      }
    } catch (_) {}
    try {
      final res = await userRef(me).collection('reservations').where('with', arrayContains: other).get();
      for (final d in res.docs) {
        if (d.data()['status'] == 'went') {
          final pid = (d.data()['placeId'] ?? '').toString();
          places.add(pid.isNotEmpty ? pid : (d.data()['name'] ?? '').toString().toLowerCase());
        }
      }
    } catch (_) {}
    return TogetherStats(since, duels, finished, places.length);
  }

  // ------------------------------------------- Correcciones de fichas

  /// Envía una corrección de la ficha de un sitio del catálogo para que la revise el admin.
  static Future<void> suggestPlaceChange(String placeId, String name, Map<String, Object?> changes, String note) =>
      fs.collection('placeSuggestions').add({
        'placeId': placeId,
        'name': name,
        'changes': changes,
        'note': note,
        'uid': uid,
        'at': FieldValue.serverTimestamp(),
        'status': 'pending',
      });

  static final Map<String, Map<String, dynamic>?> _fixCache = {};

  /// Corrección aprobada de un sitio del catálogo (o null).
  static Future<Map<String, dynamic>?> placeFix(String placeId) async {
    if (placeId.isEmpty) return null;
    if (_fixCache.containsKey(placeId)) return _fixCache[placeId];
    try {
      final d = await fs.collection('placeFixes').doc(placeId.replaceAll('/', '_')).get();
      return _fixCache[placeId] = d.data();
    } catch (_) {
      return null;
    }
  }

  /// El admin aprueba: guarda la corrección y la marca como aprobada.
  static Future<void> approvePlaceChange(DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> s) async {
    final placeId = (s['placeId'] ?? '').toString();
    final changes = Map<String, dynamic>.from((s['changes'] as Map?) ?? const {});
    final b = fs.batch();
    b.set(fs.collection('placeFixes').doc(placeId.replaceAll('/', '_')), {
      for (final e in changes.entries)
        if (e.value != null && e.value.toString().isNotEmpty) e.key: e.value,
      'at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    b.update(ref, {'status': 'approved', 'reviewedAt': FieldValue.serverTimestamp()});
    await b.commit();
  }

  /// Rechazar, cancelar o eliminar amistad.
  // ------------------------------------------------ Bloquear y denunciar
  static DocumentReference<Map<String, dynamic>> get _blocksRef =>
      fs.collection('users').doc(uid).collection('private').doc('blocks');

  /// Personas que he bloqueado (no pueden enviarme solicitudes ni avisos).
  static Stream<Set<String>> blockedStream() => _blocksRef
      .snapshots()
      .map((d) => {for (final u in (d.data()?['uids'] as List? ?? const [])) u.toString()});

  /// Bloquea a [other]: deja de ser amigo (si lo era) y ya no puede escribirme.
  static Future<void> blockUser(String other) async {
    await _blocksRef.set({'uids': FieldValue.arrayUnion([other])}, SetOptions(merge: true));
    try {
      await fs.collection('friendships').doc(pairId(uid, other)).delete();
    } catch (_) {}
  }

  static Future<void> unblockUser(String other) =>
      _blocksRef.set({'uids': FieldValue.arrayRemove([other])}, SetOptions(merge: true));

  /// Denuncia a un usuario (la revisa el administrador). reason: spam, offensive, impersonation, other.
  static Future<void> reportUser(String other, String reason, String note) =>
      fs.collection('reports').add({
        'uid': uid,
        'target': other,
        'reason': reason,
        if (note.trim().isNotEmpty) 'note': note.trim(),
        'status': 'pending',
        'at': FieldValue.serverTimestamp(),
      });

  static Future<void> removeFriendship(String id) =>
      fs.collection('friendships').doc(id).delete();

  // ------------------------------------------- Pendientes con ubicación

  /// Pendientes de listas compartidas con coordenadas (los personales se
  /// leen en directo del stream de "Mis sitios").
  static Future<List<PendingPlace>> sharedPendingWithLocation() async {
    final out = <PendingPlace>[];
    final lists = await fs
        .collection('lists')
        .where('memberIds', arrayContains: uid)
        .get();
    // Todas las listas a la vez, no una detrás de otra.
    final all = [for (final l in lists.docs) FoodList.fromDoc(l)].where((l) => !l.isDuel).toList();
    final results = await Future.wait(
        all.map((l) => listRestaurants(l.id).where('status', isEqualTo: 'pending').get()));
    for (var i = 0; i < all.length; i++) {
      for (final d in results[i].docs) {
        final r = Restaurant.fromDoc(d);
        if (r.hasLocation) out.add(PendingPlace(r, all[i]));
      }
    }
    return out;
  }

  // -------------------------------------------- Altas de la comunidad

  /// Sitios nuevos que varias personas han añadido a mano y aún no están en el catálogo.
  /// [word]: una palabra normalizada del nombre o la zona.
  static Future<List<Map<String, dynamic>>> communityPlaces(String word) async {
    final q = await fs
        .collection('communityPlaces')
        .where('words', arrayContains: word)
        .limit(20)
        .get()
        .timeout(const Duration(seconds: 6));
    return [for (final d in q.docs) {'id': d.id, ...d.data()}];
  }

  // -------------------------------------------- Restaurantes personales

  static CollectionReference<Map<String, dynamic>> get _mine =>
      userRef(uid).collection('restaurants');

  static Stream<List<Restaurant>> myRestaurantsStream() => _mine
      .snapshots()
      .map((s) => s.docs.map((d) => Restaurant.fromDoc(d)).toList());

  /// Nuevo sitio personal: "quiero ir" o ya visitado (con su fecha).
  static Future<String> addMyRestaurant(RestaurantDraft d,
      {required bool visited}) async {
    final date = d.visitedAt ?? DateTime.now();
    final ref = await _mine.add({
      ...d.toMap(),
      'status': visited ? 'visited' : 'pending',
      'wantToGo': !visited,
      'favorite': false,
      'visits': visited ? [Timestamp.fromDate(date)] : <Timestamp>[],
      'scores': <String, dynamic>{},
      'createdAt': FieldValue.serverTimestamp(),
      if (visited) 'visitedAt': Timestamp.fromDate(date),
    });
    return ref.id;
  }

  static Future<void> updateMyRestaurant(String id, Map<String, dynamic> data) =>
      _mine.doc(id).update(data);

  /// Suma una visita. La primera lo saca de "Quiero ir".
  static Future<void> addVisit(Restaurant r, DateTime date,
      {Map<String, double?>? scores}) async {
    final dates = [
      // Un visitado de antes sin lista de visitas conserva su fecha.
      if (r.visitDates.isEmpty && r.visited && r.visitedAt != null) r.visitedAt!,
      ...r.visitDates,
      date,
    ];
    final last = dates.reduce((a, b) => a.isAfter(b) ? a : b);
    await _mine.doc(r.id).update({
      'visits': dates.map(Timestamp.fromDate).toList(),
      'visitedAt': Timestamp.fromDate(last),
      'status': 'visited',
      if (!r.visited) 'wantToGo': false,
      if (scores != null) ..._ratingUpdate(r, scores, date),
    });
  }

  /// Campos para guardar una valoración y apuntarla en el historial.
  static Map<String, dynamic> _ratingUpdate(
      Restaurant r, Map<String, double?> scores, DateTime date) {
    return {
      'scores': scores,
      'history': FieldValue.arrayUnion([
        // La nota de antes del historial, para no perder el punto de partida.
        if (r.history.isEmpty && r.scores.isNotEmpty && r.lastVisit != null)
          RatingEntry(date: r.lastVisit!, scores: r.scores).toMap(),
        RatingEntry(date: date, scores: scores).toMap(),
      ]),
    };
  }

  /// Guarda tu valoración de un sitio personal en la fecha de una visita.
  static Future<void> saveMyRating(Restaurant r, Map<String, double?> scores,
          {DateTime? date}) =>
      _mine.doc(r.id).update(_ratingUpdate(r, scores, date ?? r.lastVisit ?? DateTime.now()));

  /// Quita la última visita (por si se sumó sin querer).
  static Future<void> removeLastVisit(Restaurant r, {bool? keepWantToGo}) async {
    final dates = [...r.visitDates]..sort();
    if (dates.isEmpty) return;
    return removeVisit(r, dates.last, keepWantToGo: keepWantToGo);
  }

  /// Quita una visita concreta. Si era la única, el sitio deja de estar en Visitados y
  /// [keepWantToGo] dice si se queda en "Quiero ir".
  static Future<void> removeVisit(Restaurant r, DateTime date, {bool? keepWantToGo}) async {
    final dates = [...r.visitDates]..sort();
    final i = dates.indexWhere((d) => d.isAtSameMomentAs(date));
    if (i >= 0) dates.removeAt(i);
    await _mine.doc(r.id).update({
      'visits': dates.map(Timestamp.fromDate).toList(),
      'visitedAt': dates.isEmpty ? FieldValue.delete() : Timestamp.fromDate(dates.last),
      'status': dates.isEmpty ? 'pending' : 'visited',
      if (dates.isEmpty) 'favorite': false,
      if (dates.isEmpty && keepWantToGo != null) 'wantToGo': keepWantToGo,
    });
  }

  /// ¿Ya tienes este sitio? Mismo sitio del catálogo, o mismo nombre a menos de 150 m
  /// (o mismo nombre sin ubicación).
  static Future<Restaurant?> findMine(RestaurantDraft d) async =>
      _findSame((await _mine.get()).docs.map(Restaurant.fromDoc), d);

  /// El mismo sitio ya propuesto en una lista o duelo (para avisar antes de duplicarlo).
  static Future<Restaurant?> findInList(String listId, RestaurantDraft d) async =>
      _findSame((await listRestaurants(listId).get()).docs.map(Restaurant.fromDoc), d);

  static Restaurant? _findSame(Iterable<Restaurant> items, RestaurantDraft d) {
    String n(String x) => x.toLowerCase().replaceAll(RegExp(r'[^a-z0-9áéíóúüñ]+'), ' ').trim();
    final name = n(d.name);
    for (final r in items) {
      if (d.osmId.isNotEmpty && r.osmId == d.osmId) return r;
      if (name.isEmpty || n(r.name) != name) continue;
      if (d.lat == null || r.lat == null || d.lng == null || r.lng == null) return r;
      final dy = (d.lat! - r.lat!) * 111000.0;
      final dx = (d.lng! - r.lng!) * 111000.0 * 0.78;
      if (dx * dx + dy * dy < 150 * 150) return r;
    }
    return null;
  }

  /// Grupos de sitios tuyos que parecen el mismo (mismo id del catálogo, o mismo
  /// nombre a menos de 150 m). Solo se muestran: fusionar lo decide el usuario.
  static List<List<Restaurant>> duplicateGroups(List<Restaurant> all) {
    // Cubos por id del catálogo y por nombre normalizado: evita comparar todos con todos.
    String n(String x) => x.toLowerCase().replaceAll(RegExp(r'[^a-z0-9áéíóúüñ]+'), ' ').trim();
    final buckets = <String, List<Restaurant>>{};
    for (final r in all) {
      if (r.osmId.isNotEmpty) (buckets['id:${r.osmId}'] ??= []).add(r);
      final k = n(r.name);
      if (k.isNotEmpty) (buckets['n:$k'] ??= []).add(r);
    }
    bool near(Restaurant a, Restaurant b) {
      if (a.lat == null || b.lat == null || a.lng == null || b.lng == null) return true;
      final dy = (a.lat! - b.lat!) * 111000.0;
      final dx = (a.lng! - b.lng!) * 111000.0 * 0.78;
      return dx * dx + dy * dy < 150 * 150;
    }
    final used = <String>{};
    final out = <List<Restaurant>>[];
    for (final e in buckets.entries) {
      final items = e.value.where((r) => !used.contains(r.id)).toList();
      if (items.length < 2) continue;
      final byId = e.key.startsWith('id:');
      for (final r in items) {
        if (used.contains(r.id)) continue;
        final group = [r];
        for (final o in items) {
          if (o.id == r.id || used.contains(o.id)) continue;
          if (r.notSameAs.contains(o.id) || o.notSameAs.contains(r.id)) continue;
          if (byId || near(r, o)) group.add(o);
        }
        if (group.length > 1) {
          used.addAll(group.map((g) => g.id));
          out.add(group);
        }
      }
    }
    return out;
  }

  /// "No son el mismo": no se vuelven a proponer como repetidos.
  static Future<void> markNotSame(List<Restaurant> group) async {
    final b = fs.batch();
    for (final r in group) {
      b.update(_mine.doc(r.id), {
        'notSameAs': FieldValue.arrayUnion([for (final o in group) if (o.id != r.id) o.id]),
      });
    }
    await b.commit();
  }

  /// Fusiona [drop] en [keep]: une visitas e historial, conserva favorito/Quiero ir,
  /// rellena los datos que falten y borra [drop]. Tu nota actual es la de [keep]
  /// (o la de [drop] si [keep] no tenía).
  static Future<void> mergeRestaurants(Restaurant keep, Restaurant drop) async {
    final days = <String, DateTime>{};
    for (final d in [
      ...keep.visitDates,
      ...drop.visitDates,
      if (keep.visitDates.isEmpty && keep.visited && keep.visitedAt != null) keep.visitedAt!,
      if (drop.visitDates.isEmpty && drop.visited && drop.visitedAt != null) drop.visitedAt!,
    ]) {
      days['${d.year}-${d.month}-${d.day}'] = d;
    }
    final visits = days.values.toList()..sort();
    String pick(String a, String b) => a.trim().isNotEmpty ? a : b;
    final notes = [keep.notes.trim(), drop.notes.trim()].where((t) => t.isNotEmpty).toSet().join('\n');
    final scores = keep.scores.isNotEmpty ? keep.scores : drop.scores;
    final history = [...keep.history, ...drop.history]..sort((a, b) => a.date.compareTo(b.date));
    final visited = keep.visited || drop.visited;
    await _mine.doc(keep.id).update({
      'zone': pick(keep.zone, drop.zone),
      'cuisine': pick(keep.cuisine, drop.cuisine),
      'address': pick(keep.address, drop.address),
      'phone': pick(keep.phone, drop.phone),
      'website': pick(keep.website, drop.website),
      'email': pick(keep.email, drop.email),
      'osmId': pick(keep.osmId, drop.osmId),
      if (keep.lat == null && drop.lat != null) ...{'lat': drop.lat, 'lng': drop.lng},
      'notes': notes,
      'favorite': keep.favorite || drop.favorite,
      'wantToGo': visited ? (keep.wantToGo && drop.wantToGo) || (keep.visited && keep.wantToGo) : true,
      'status': visited ? 'visited' : 'pending',
      'visits': visits.map(Timestamp.fromDate).toList(),
      if (visits.isNotEmpty) 'visitedAt': Timestamp.fromDate(visits.last),
      'scores': scores,
      'history': history.map((h) => h.toMap()).toList(),
    });
    await _mine.doc(drop.id).delete();
  }

  static Future<void> setWantToGo(String id, bool value) =>
      _mine.doc(id).update({'wantToGo': value});

  static Future<void> setFavorite(String id, bool value) =>
      _mine.doc(id).update({'favorite': value});

  static Future<void> deleteMyRestaurant(String id) => _mine.doc(id).delete();

  // ------------------------------------------------- Listas y duelos

  static DocumentReference<Map<String, dynamic>> listRef(String id) =>
      fs.collection('lists').doc(id);

  static Stream<List<FoodList>> myListsStream() => fs
      .collection('lists')
      .where('memberIds', arrayContains: uid)
      .snapshots()
      .map((s) => s.docs.map((d) => FoodList.fromDoc(d)).toList());

  static Stream<FoodList?> listStream(String id) => listRef(id)
      .snapshots()
      .map((d) => d.exists ? FoodList.fromDoc(d) : null);

  static const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String _newCode() {
    final r = Random.secure();
    return List.generate(6, (_) => _codeChars[r.nextInt(_codeChars.length)])
        .join();
  }

  static Future<String> _freeCode({String avoid = ''}) async {
    var code = _newCode();
    for (var i = 0; i < 5; i++) {
      if (code != avoid && !(await fs.collection('invites').doc(code).get()).exists) break;
      code = _newCode();
    }
    return code;
  }

  /// Enlace "solo ver" de una lista antigua (se crea la primera vez que se pide).
  static Future<String> ensureViewerCode(FoodList l) async {
    if (l.viewerCode.isNotEmpty) return l.viewerCode;
    final code = await _freeCode(avoid: l.inviteCode);
    final batch = fs.batch();
    batch.set(fs.collection('invites').doc(code), {
      'listId': l.id,
      'type': l.type,
      'name': l.name,
      'role': 'viewer',
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    batch.update(listRef(l.id), {'viewerCode': code});
    await batch.commit();
    return code;
  }

  static Future<String> createList({
    required String type,
    required String name,
    Map<String, dynamic> extra = const {},
  }) async {
    final me = uid;
    final profile = await getProfile(me);
    final code = await _freeCode();
    // Las listas llevan dos enlaces: uno para editar y otro para solo ver.
    final viewerCode = type == 'shared' ? await _freeCode(avoid: code) : '';
    final ref = fs.collection('lists').doc();
    final batch = fs.batch();
    batch.set(ref, {
      'type': type,
      'name': name,
      'ownerId': me,
      'memberIds': [me],
      'members': {me: profile?.alias ?? 'Yo'},
      'inviteCode': code,
      if (viewerCode.isNotEmpty) 'viewerCode': viewerCode,
      'createdAt': FieldValue.serverTimestamp(),
      ...extra,
    });
    batch.set(fs.collection('invites').doc(code), {
      'listId': ref.id,
      'type': type,
      'name': name,
      'createdBy': me,
      'createdAt': FieldValue.serverTimestamp(),
    });
    if (viewerCode.isNotEmpty) {
      batch.set(fs.collection('invites').doc(viewerCode), {
        'listId': ref.id,
        'type': type,
        'name': name,
        'role': 'viewer',
        'createdBy': me,
        'createdAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    // Retados al crear el duelo: que les llegue el aviso.
    final invited = [for (final u in (extra['invitedIds'] as List? ?? const [])) u.toString()];
    if (invited.isNotEmpty) {
      Notify.send(invited, 'duel_invite', '¡Te han retado!', '${profile?.alias ?? 'Alguien'} te reta en "$name".',
          link: 'duel:${ref.id}');
    }
    return ref.id;
  }

  static Future<JoinResult> joinWithCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) throw const JoinError('Escribe un código.');
    final inv = await fs.collection('invites').doc(code).get();
    if (!inv.exists) {
      throw const JoinError('No hay ningún duelo ni lista con ese código.');
    }
    final data = inv.data()!;
    final listId = data['listId'] as String;
    final type = (data['type'] ?? 'shared').toString();

    // Si ya soy miembro, puedo leerla y no hace falta unirse.
    try {
      final l = await listRef(listId).get();
      if (l.exists) return JoinResult(listId, type);
    } on FirebaseException catch (_) {
      // No soy miembro todavía.
    }

    final me = uid;
    final profile = await getProfile(me);
    final viewer = type != 'duel' && data['role'] == 'viewer';
    Map<String, Object> join({required bool asViewer}) => {
          'memberIds': FieldValue.arrayUnion([me]),
          'members.$me': profile?.alias ?? 'Alguien',
          if (type != 'duel') 'joinedWith.$me': code,
          if (asViewer) 'viewerIds': FieldValue.arrayUnion([me]),
        };
    try {
      try {
        await listRef(listId).update(join(asViewer: viewer));
      } on FirebaseException catch (e) {
        // Listas antiguas con "solo ver por enlace": se entra como lector.
        if (e.code != 'permission-denied' || type == 'duel' || viewer) rethrow;
        await listRef(listId).update(join(asViewer: true));
      }
    } on FirebaseException catch (e) {
      if (e.code == 'not-found') {
        throw const JoinError('Ese duelo o lista ya no existe.');
      }
      if (e.code == 'permission-denied') {
        throw JoinError(type == 'duel'
            ? 'Ese duelo ya ha empezado o está completo (máximo 10).'
            : 'No ha sido posible unirse a la lista.');
      }
      rethrow;
    }
    return JoinResult(listId, type);
  }

  static Future<void> leaveList(String listId) {
    final me = uid;
    return listRef(listId).update({
      'memberIds': FieldValue.arrayRemove([me]),
      'members.$me': FieldValue.delete(),
    });
  }

  static Future<void> renameList(String listId, String name) =>
      listRef(listId).update({'name': name});

  static Future<void> deleteList(FoodList l) async {
    final rs = await listRestaurants(l.id).get();
    final refs = <DocumentReference<Map<String, dynamic>>>[];
    for (final r in rs.docs) {
      for (final m in l.memberIds) {
        refs.add(listRatings(l.id).doc('${r.id}_$m'));
      }
      refs.add(r.reference);
    }
    refs.add(fs.collection('invites').doc(l.inviteCode));
    if (l.viewerCode.isNotEmpty) refs.add(fs.collection('invites').doc(l.viewerCode));
    await _deleteInChunks(refs);
    await listRef(l.id).delete();
  }

  /// Duelos a los que me han retado y aún no he respondido.
  static Stream<List<FoodList>> invitationsStream() => fs
      .collection('lists')
      .where('invitedIds', arrayContains: uid)
      .snapshots()
      .map((s) => s.docs
          .map((d) => FoodList.fromDoc(d))
          .where((l) => l.isDuel && l.isLobby)
          .toList());

  /// Listas a las que me han invitado y aún no he respondido.
  static Stream<List<FoodList>> listInvitationsStream() => fs
      .collection('lists')
      .where('invitedIds', arrayContains: uid)
      .snapshots()
      .map((s) => s.docs.map((d) => FoodList.fromDoc(d)).where((l) => !l.isDuel).toList());

  static Future<void> acceptInvite(FoodList l) async {
    final me = uid;
    final profile = await getProfile(me);
    await listRef(l.id).update({
      'memberIds': FieldValue.arrayUnion([me]),
      'members.$me': profile?.alias ?? 'Alguien',
      'invitedIds': FieldValue.arrayRemove([me]),
    });
    Notify.send([l.ownerId], 'duel_joined', 'Han aceptado tu reto',
        '${profile?.alias ?? 'Alguien'} se ha unido a "${l.name}".', link: 'duel:${l.id}');
  }

  static Future<void> declineInvite(FoodList l) =>
      listRef(l.id).update({'invitedIds': FieldValue.arrayRemove([uid])});

  /// El creador invita a más amigos mientras el duelo está en la sala de espera.
  static Future<void> inviteToDuel(FoodList l, List<String> uids) async {
    await listRef(l.id).update({'invitedIds': FieldValue.arrayUnion(uids)});
    final a = await Notify.myAlias();
    Notify.send(uids, 'duel_invite', '¡Te han retado!', '$a te reta en "${l.name}".',
        link: 'duel:${l.id}');
  }

  /// Amigos aceptados (uids).
  static Future<List<String>> friendUids() async {
    final s = await friendshipsQuery().get();
    return s.docs
        .map((d) => Friendship.fromDoc(d, uid))
        .where((f) => f.isAccepted)
        .map((f) => f.otherUid)
        .toList();
  }

  static Future<void> startDuel(FoodList l) async {
    await listRef(l.id).update({
      'invitedIds': <String>[],
      'status': 'active',
      'startedAt': FieldValue.serverTimestamp(),
      if (l.endMode == 'date')
        'endsAt': Timestamp.fromDate(DateTime.now().add(Duration(days: l.durationDays))),
    });
    Notify.send(l.memberIds, 'duel_started', '¡Empieza el duelo!',
        '"${l.name}" ya está en marcha. Propón tus sitios.', link: 'duel:${l.id}');
  }

  // ------------------------------------------- Duelos: exprés, retirarse, revancha

  static String _cut(String s, int n) => String.fromCharCodes(s.runes.take(n));

  /// Apartados del duelo exprés: comida, calidad-precio, atención y ambiente.
  static const expressCategoryIds = ['comida', 'calidad_precio', 'atencion', 'ambiente'];

  /// Duelo exprés: 1 sitio por persona, 4 apartados, nombre automático. Devuelve el id.
  static Future<String> createExpressDuel(List<String> rivals, {String? name}) async {
    final me = await getProfile(uid);
    final names = <String>[me?.alias ?? 'Yo'];
    for (final r in rivals.take(2)) {
      names.add((await ProfileCache.get(r))?.alias ?? '?');
    }
    final auto = rivals.length <= 2
        ? names.join(' vs ')
        : '${names.first} y ${rivals.length} más';
    return createList(type: 'duel', name: _cut(name ?? '⚡ $auto', 60), extra: {
      'status': 'lobby',
      'endMode': 'count',
      'durationDays': 30,
      'perPerson': 1,
      'categories': [
        for (final c in defaultCategories)
          if (expressCategoryIds.contains(c.id)) c.toMap(),
      ],
      'prize': '',
      'winBy': 'others',
      'express': true,
      if (rivals.isNotEmpty) 'invitedIds': rivals,
    });
  }

  /// Revancha: mismo grupo (los que siguen en el duelo) y mismas condiciones.
  /// "Cenas · revancha", "Cenas · revancha 2"…
  static String rematchName(FoodList l) {
    final base = l.name.replaceAll(RegExp(r'\s*·\s*revancha( \d+)?$'), '');
    final n = RegExp(r'revancha (\d+)$').firstMatch(l.name);
    final next = n != null ? int.parse(n.group(1)!) + 1 : (l.name.endsWith('revancha') ? 2 : 1);
    return _cut(next == 1 ? '$base · revancha' : '$base · revancha $next', 60);
  }

  /// Rivales de la revancha: los mismos de antes (menos yo).
  static List<String> rematchRivals(FoodList l) => [for (final u in l.memberIds) if (u != uid) u].take(9).toList();

  static Future<String> createRematch(FoodList l) async {
    final rivals = rematchRivals(l);
    final name = rematchName(l);
    return createList(type: 'duel', name: name, extra: {
      'status': 'lobby',
      'endMode': l.endMode,
      'durationDays': l.durationDays,
      'perPerson': l.perPerson,
      'categories': l.categories.map((c) => c.toMap()).toList(),
      'prize': l.prize,
      'winBy': l.winBy,
      if (l.express) 'express': true,
      if (rivals.isNotEmpty) 'invitedIds': rivals,
      'rematchOf': l.id,
    });
  }

  /// Duelos sin terminar en los que estamos [other] y yo compitiendo.
  static Future<List<FoodList>> openDuelsWith(String other) async {
    final s = await fs.collection('lists').where('memberIds', arrayContains: uid).get();
    return s.docs
        .map((d) => FoodList.fromDoc(d))
        .where((l) => l.isDuel && !l.isFinished && l.memberIds.contains(other) && !l.isRetired(other))
        .toList();
  }

  /// Borra un duelo de dos. Lo que no se pueda borrar (notas ajenas) se queda sin lista y nadie lo ve.
  static Future<void> deleteTwoPlayerDuel(FoodList l) async {
    try {
      await deleteList(l);
      return;
    } catch (_) {}
    final rs = await listRestaurants(l.id).get();
    for (final r in rs.docs) {
      for (final m in l.memberIds) {
        try {
          await listRatings(l.id).doc('${r.id}_$m').delete();
        } catch (_) {}
      }
      try {
        await r.reference.delete();
      } catch (_) {}
    }
    await listRef(l.id).delete();
  }

  /// El creador saca a [who] de un duelo de más de dos y, si [dropRatings], borra sus notas.
  static Future<void> removeFromDuel(FoodList l, String who, {required bool dropRatings}) async {
    await kickFromDuel(l, who);
    if (!dropRatings) return;
    final rs = await listRestaurants(l.id).get();
    await _deleteInChunks([for (final r in rs.docs) listRatings(l.id).doc('${r.id}_$who')]);
  }

  /// "Me retiro": sigues viendo el duelo pero ya no compites.
  static Future<void> retireFromDuel(FoodList l) async {
    await listRef(l.id).update({'retiredIds': FieldValue.arrayUnion([uid])});
    final a = await Notify.myAlias();
    Notify.send(l.memberIds, 'duel_update', 'Se ha retirado alguien',
        '$a se ha retirado de "${l.name}". Seguís sin su parte.', link: 'duel:${l.id}');
  }

  /// El creador expulsa a alguien. En la sala de espera sale del duelo; en marcha,
  /// deja de competir (sus notas ya puestas no cuentan para ganar).
  static Future<void> kickFromDuel(FoodList l, String who) async {
    if (l.isLobby) {
      await listRef(l.id).update({
        'memberIds': FieldValue.arrayRemove([who]),
        'members.$who': FieldValue.delete(),
      });
    } else {
      await listRef(l.id).update({
        'retiredIds': FieldValue.arrayUnion([who]),
        'kickedIds': FieldValue.arrayUnion([who]),
      });
    }
    Notify.send([who], 'duel_update', 'Te han sacado de un duelo',
        'El creador de "${l.name}" te ha sacado del duelo.', link: 'duel:${l.id}');
  }

  /// El creador termina el duelo con lo que haya.
  static Future<void> finishDuelNow(FoodList l) async {
    await listRef(l.id).update({
      'status': 'finished',
      'finishedAt': FieldValue.serverTimestamp(),
      'closedBy': 'owner',
    });
    final a = await Notify.myAlias();
    Notify.send(l.memberIds, 'duel_finished', 'Duelo terminado',
        '$a ha terminado "${l.name}" con lo que había. Ya están los resultados.', link: 'duel:${l.id}');
  }

  static Future<void> finishDuel(String listId) async {
    await listRef(listId).update({
      'status': 'finished',
      'finishedAt': FieldValue.serverTimestamp(),
    });
    try {
      final l = FoodList.fromDoc(await listRef(listId).get());
      Notify.send(l.memberIds, 'duel_finished', 'Duelo terminado',
          'Ya están los resultados de "${l.name}".', link: 'duel:$listId');
    } catch (_) {}
  }

  // ------------------------------------ Restaurantes y notas de una lista

  static CollectionReference<Map<String, dynamic>> listRestaurants(String id) =>
      listRef(id).collection('restaurants');

  static CollectionReference<Map<String, dynamic>> listRatings(String id) =>
      listRef(id).collection('ratings');

  static Stream<List<Restaurant>> listRestaurantsStream(String id) =>
      listRestaurants(id)
          .snapshots()
          .map((s) => s.docs.map((d) => Restaurant.fromDoc(d)).toList());

  static Future<List<Restaurant>> getListRestaurants(String id) async {
    final s = await listRestaurants(id).get();
    return s.docs.map((d) => Restaurant.fromDoc(d)).toList();
  }

  static Future<String> addListRestaurant(String listId, RestaurantDraft d,
      {required bool visited}) async {
    final ref = await listRestaurants(listId).add({
      'status': visited ? 'visited' : 'pending',
      ...d.toMap(),
      'proposedBy': uid,
      'ratedBy': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
      if (d.plan == null && visited && d.visitedAt == null)
        'visitedAt': Timestamp.fromDate(DateTime.now()),
    });
    try {
      final l = FoodList.fromDoc(await listRef(listId).get());
      final a = await Notify.myAlias();
      Notify.send(
        l.memberIds,
        l.isDuel ? 'duel_proposal' : 'list_added',
        l.isDuel ? 'Nueva propuesta' : 'Nuevo sitio en la lista',
        '$a ha añadido ${d.name} a "${l.name}".',
        link: l.isDuel ? 'duel:$listId' : 'list:$listId',
      );
    } catch (_) {}
    return ref.id;
  }

  /// Cambia el estado de una propuesta (cualquier participante).
  static Future<void> setListPlan(String listId, String restaurantId, String plan,
          {DateTime? date}) =>
      listRestaurants(listId).doc(restaurantId).update({
        'plan': plan,
        'status': plan == 'visited' ? 'visited' : 'pending',
        'bookedFor': plan == 'booked' && date != null ? Timestamp.fromDate(date) : null,
        'visitedAt': plan == 'visited' && date != null ? Timestamp.fromDate(date) : null,
      });

  static Future<void> updateListRestaurant(
          String listId, String restaurantId, Map<String, dynamic> data) =>
      listRestaurants(listId).doc(restaurantId).update(data);

  static Future<void> deleteListRestaurant(FoodList l, String restaurantId) async {
    final batch = fs.batch();
    for (final m in l.memberIds) {
      batch.delete(listRatings(l.id).doc('${restaurantId}_$m'));
    }
    batch.delete(listRestaurants(l.id).doc(restaurantId));
    await batch.commit();
  }

  /// Mis notas en una lista (lo único que puedo leer mientras dura un duelo).
  static Stream<List<Rating>> myListRatingsStream(String listId) =>
      listRatings(listId)
          .where('uid', isEqualTo: uid)
          .snapshots()
          .map((s) => s.docs.map((d) => Rating.fromDoc(d)).toList());

  /// Todas las notas (listas compartidas, o duelos ya terminados).
  static Stream<List<Rating>> allListRatingsStream(String listId) =>
      listRatings(listId)
          .snapshots()
          .map((s) => s.docs.map((d) => Rating.fromDoc(d)).toList());

  static Future<List<Rating>> getListRatings(String listId) async {
    final s = await listRatings(listId).get();
    return s.docs.map((d) => Rating.fromDoc(d)).toList();
  }

  static Future<void> saveListRating(
      String listId, Restaurant r, Map<String, double?> scores) async {
    final me = uid;
    final batch = fs.batch();
    batch.set(listRatings(listId).doc('${r.id}_$me'), {
      'restaurantId': r.id,
      'uid': me,
      'scores': scores,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    if (!r.ratedBy.contains(me)) {
      batch.update(listRestaurants(listId).doc(r.id), {
        'ratedBy': FieldValue.arrayUnion([me]),
      });
    }
    await batch.commit();
  }

  // ------------------------------------------------- Listas: invitar y roles

  /// Invita a amigos a una lista (como editores o como lectores).
  static Future<void> inviteToList(FoodList l, List<String> uids, {required bool asViewer}) async {
    final fresh = [for (final u in uids) if (!l.memberIds.contains(u)) u];
    if (fresh.isEmpty) return;
    await listRef(l.id).update({
      'invitedIds': FieldValue.arrayUnion(fresh),
      if (asViewer) 'invitedViewerIds': FieldValue.arrayUnion(fresh),
    });
    final a = await Notify.myAlias();
    Notify.send(fresh, 'list_invite', 'Te invitan a una lista',
        '$a te invita a "${l.name}"${asViewer ? ' (para verla)' : ''}.', link: 'list:${l.id}');
  }

  static Future<void> acceptListInvite(FoodList l) async {
    final me = uid;
    final profile = await getProfile(me);
    final asViewer = l.invitedViewerIds.contains(me);
    await listRef(l.id).update({
      'memberIds': FieldValue.arrayUnion([me]),
      'members.$me': profile?.alias ?? 'Alguien',
      'invitedIds': FieldValue.arrayRemove([me]),
      if (asViewer) 'invitedViewerIds': FieldValue.arrayRemove([me]),
      if (asViewer) 'viewerIds': FieldValue.arrayUnion([me]),
    });
    Notify.send([l.ownerId], 'list_added', 'Han aceptado tu invitación',
        '${profile?.alias ?? 'Alguien'} se ha unido a "${l.name}".', link: 'list:${l.id}');
  }

  static Future<void> declineListInvite(FoodList l) => listRef(l.id).update({
        'invitedIds': FieldValue.arrayRemove([uid]),
        if (l.invitedViewerIds.contains(uid)) 'invitedViewerIds': FieldValue.arrayRemove([uid]),
      });

  /// El creador cambia a alguien entre editor y lector.
  static Future<void> setListViewer(FoodList l, String who, bool viewer) =>
      listRef(l.id).update({
        'viewerIds': viewer ? FieldValue.arrayUnion([who]) : FieldValue.arrayRemove([who]),
      });

  /// Quien entra con el enlace o el código: lector (true) o editor (false).
  static Future<void> setJoinAsViewer(FoodList l, bool viewer) =>
      listRef(l.id).update({'joinAsViewer': viewer});

  /// El creador saca a alguien de la lista.
  static Future<void> removeFromList(FoodList l, String who) => listRef(l.id).update({
        'memberIds': FieldValue.arrayRemove([who]),
        'members.$who': FieldValue.delete(),
        if (l.viewerIds.contains(who)) 'viewerIds': FieldValue.arrayRemove([who]),
      });

  /// Listas: marcar/desmarcar lo tuyo ("he ido" o "quiero ir"). No cambia nada a los demás.
  static Future<void> toggleListTag(String listId, Restaurant r, String field, bool on) =>
      listRestaurants(listId).doc(r.id).update({
        field: on ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
      });

  /// Tu valoración en una lista se guarda también en Mis sitios (como visita), para que
  /// lo tengas en tus Visitados y en tus estadísticas.
  static Future<void> copyListVisitToMine(Restaurant r, Map<String, double?> scores) async {
    final draft = RestaurantDraft(
      name: r.name, zone: r.zone, cuisine: r.cuisine, address: r.address, lat: r.lat, lng: r.lng,
      phone: r.phone, website: r.website, email: r.email, osmId: r.osmId,
    );
    final now = DateTime.now();
    final same = await findMine(draft);
    if (same != null) {
      final today = same.visitDates.any((d) => d.year == now.year && d.month == now.month && d.day == now.day);
      if (today) {
        await saveMyRating(same, scores, date: now);
      } else {
        await addVisit(same, now, scores: scores);
      }
    } else {
      final id = await addMyRestaurant(RestaurantDraft(
        name: draft.name, zone: draft.zone, cuisine: draft.cuisine, address: draft.address,
        lat: draft.lat, lng: draft.lng, phone: draft.phone, website: draft.website,
        email: draft.email, osmId: draft.osmId, visitedAt: now,
      ), visited: true);
      await _mine.doc(id).update(_ratingUpdate(
          Restaurant(id: id, name: draft.name), scores, now));
    }
  }

  // ------------------------------------------------------------ Utilidades

  static Future<void> _deleteInChunks(
      List<DocumentReference<Map<String, dynamic>>> refs) async {
    for (var i = 0; i < refs.length; i += 400) {
      final batch = fs.batch();
      for (final r in refs.skip(i).take(400)) {
        batch.delete(r);
      }
      await batch.commit();
    }
  }
}

/// Caché sencilla de perfiles para mostrar avatares y alias.
class ProfileCache {
  ProfileCache._();

  static final Map<String, Future<UserProfile?>> _cache = {};

  static Future<UserProfile?> get(String uid) =>
      _cache.putIfAbsent(uid, () => Db.getProfile(uid).catchError((_) => null));

  static void invalidate(String uid) => _cache.remove(uid);
}


/// El alias no cumple las normas (muy corto, reservado…).
class AliasInvalid implements Exception {
  final String message;
  const AliasInvalid(this.message);
  @override
  String toString() => message;
}

/// El alias elegido ya lo tiene otra persona.
class AliasTaken implements Exception {
  const AliasTaken();
  @override
  String toString() => tr('Ese alias ya lo usa otra persona. Elige otro.');
}

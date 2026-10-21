import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/food_list.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';

class JoinError implements Exception {
  final String message;
  const JoinError(this.message);
  @override
  String toString() => message;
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
    await userRef(p.uid).set(p.toMap(), SetOptions(merge: true));
    ProfileCache.invalidate(p.uid);
  }

  static Future<void> deleteMyData() async {
    final mine = await _mine.get();
    final refs = [...mine.docs.map((d) => d.reference), userRef(uid)];
    await _deleteInChunks(refs);
  }

  // -------------------------------------------- Restaurantes personales

  static CollectionReference<Map<String, dynamic>> get _mine =>
      userRef(uid).collection('restaurants');

  static Stream<List<Restaurant>> myRestaurantsStream() => _mine
      .snapshots()
      .map((s) => s.docs.map((d) => Restaurant.fromDoc(d)).toList());

  static Future<String> addMyRestaurant(RestaurantDraft d,
      {required bool visited}) async {
    final ref = await _mine.add({
      ...d.toMap(),
      'status': visited ? 'visited' : 'pending',
      'scores': <String, dynamic>{},
      'createdAt': FieldValue.serverTimestamp(),
      if (visited && d.visitedAt == null)
        'visitedAt': Timestamp.fromDate(DateTime.now()),
    });
    return ref.id;
  }

  static Future<void> updateMyRestaurant(String id, Map<String, dynamic> data) =>
      _mine.doc(id).update(data);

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

  static Future<String> createList({
    required String type,
    required String name,
    Map<String, dynamic> extra = const {},
  }) async {
    final me = uid;
    final profile = await getProfile(me);
    var code = _newCode();
    for (var i = 0; i < 5; i++) {
      final existing = await fs.collection('invites').doc(code).get();
      if (!existing.exists) break;
      code = _newCode();
    }
    final ref = fs.collection('lists').doc();
    final batch = fs.batch();
    batch.set(ref, {
      'type': type,
      'name': name,
      'ownerId': me,
      'memberIds': [me],
      'members': {me: profile?.alias ?? 'Yo'},
      'inviteCode': code,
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
    await batch.commit();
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
    try {
      await listRef(listId).update({
        'memberIds': FieldValue.arrayUnion([me]),
        'members.$me': profile?.alias ?? 'Alguien',
      });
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
    await _deleteInChunks(refs);
    await listRef(l.id).delete();
  }

  static Future<void> startDuel(FoodList l) => listRef(l.id).update({
        'status': 'active',
        'startedAt': FieldValue.serverTimestamp(),
        if (l.endMode == 'date')
          'endsAt': Timestamp.fromDate(
              DateTime.now().add(Duration(days: l.durationDays))),
      });

  static Future<void> finishDuel(String listId) => listRef(listId).update({
        'status': 'finished',
        'finishedAt': FieldValue.serverTimestamp(),
      });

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
      ...d.toMap(),
      'status': visited ? 'visited' : 'pending',
      'proposedBy': uid,
      'ratedBy': <String>[],
      'createdAt': FieldValue.serverTimestamp(),
      if (visited && d.visitedAt == null)
        'visitedAt': Timestamp.fromDate(DateTime.now()),
    });
    return ref.id;
  }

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

import 'package:cloud_firestore/cloud_firestore.dart';

import 'db.dart';

/// Aviso dentro de la app (campana de Inicio).
class AppNotice {
  final String id;
  final String type;
  final String title;
  final String body;
  final String link; // 'duel:<id>', 'list:<id>', 'friends', 'preload' o ''
  final DateTime? at;
  final bool read;
  const AppNotice(this.id, this.type, this.title, this.body, this.link, this.at, this.read);

  factory AppNotice.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const {};
    return AppNotice(
      d.id,
      (m['type'] ?? '').toString(),
      (m['title'] ?? '').toString(),
      (m['body'] ?? '').toString(),
      (m['link'] ?? '').toString(),
      (m['at'] as Timestamp?)?.toDate(),
      m['read'] == true,
    );
  }
}

/// Avisos: los que nacen de una acción los escribe la app de quien la hace;
/// los de tiempo (duelo terminado, te falta puntuar) los escribe el proceso programado.
class Notify {
  Notify._();

  static const types = {
    'friend_request', 'friend_accepted', 'duel_invite', 'duel_joined', 'duel_started',
    'duel_proposal', 'duel_finished', 'duel_reminder', 'list_added',
    'reservation_reminder', 'reservation_check', 'list_invite', 'duel_update', 'duel_rematch',
  };

  static CollectionReference<Map<String, dynamic>> _col(String uid) =>
      Db.userRef(uid).collection('notifications');

  static Stream<List<AppNotice>> stream() => _col(Db.uid)
      .orderBy('at', descending: true)
      .limit(60)
      .snapshots()
      .map((s) => s.docs.map(AppNotice.fromDoc).toList())
      .handleError((_) {});

  static Stream<int> unread() => _col(Db.uid)
      .where('read', isEqualTo: false)
      .snapshots()
      .map((s) => s.size)
      .handleError((_) {});

  static Future<void> markRead(String id) => _col(Db.uid).doc(id).update({'read': true});

  static Future<void> markAllRead() async {
    final s = await _col(Db.uid).where('read', isEqualTo: false).get();
    final b = Db.fs.batch();
    for (final d in s.docs) {
      b.update(d.reference, {'read': true});
    }
    await b.commit();
  }

  static Future<void> clear(String id) => _col(Db.uid).doc(id).delete();

  /// Envía un aviso a otras personas (nunca a uno mismo). Si falla, no interrumpe nada.
  static Future<void> send(Iterable<String> to, String type, String title, String body,
      {String link = ''}) async {
    final targets = to.where((u) => u.isNotEmpty && u != Db.uid).toSet();
    if (targets.isEmpty || !types.contains(type)) return;
    try {
      final b = Db.fs.batch();
      for (final u in targets) {
        b.set(_col(u).doc(), {
          'type': type,
          'title': title,
          'body': body,
          'link': link,
          'from': Db.uid,
          'read': false,
          'at': FieldValue.serverTimestamp(),
        });
      }
      await b.commit();
    } catch (_) {}
  }

  static Future<String> myAlias() async => (await Db.getProfile(Db.uid))?.alias ?? 'Alguien';
}

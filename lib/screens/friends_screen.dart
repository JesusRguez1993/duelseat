import 'dart:async';

import 'package:flutter/material.dart';
import '../utils/invite_link.dart';
import '../services/metrics.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import '../utils/format.dart';
import 'duel_screen.dart';
import 'duel_express.dart';

import '../models/profile.dart';
import '../services/db.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import 'duel_create_screen.dart';
import '../l10n/i18n.dart';
import 'tutorial_screen.dart';

/// Pestaña Amigos: solicitudes recibidas, enviadas y lista de amigos.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  late final Stream<List<Friendship>> _stream = Db.friendshipsStream();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Amigos'))),
      floatingActionButton: FloatingActionButton.extended(
        key: TourKeys.friendFab,
        heroTag: 'fab-friends',
        onPressed: () => openFriendSearch(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(tr('Añadir amigo')),
      ),
      body: StreamBuilder<List<Friendship>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(trf('Error: {0}', [snap.error])));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final incoming = all.where((f) => f.isPending && f.incoming).toList();
          final outgoing = all.where((f) => f.isPending && !f.incoming).toList();
          final friends = all.where((f) => f.isAccepted).toList();
          if (all.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
              children: [
                EmptyState(
                  emoji: '👋',
                  title: tr('Aún no tienes amigos aquí'),
                  message: tr('Búscalos por su alias o por su email para retaros a duelos '
                      'y compartir listas.'),
                  inList: true,
                  action: FilledButton.icon(
                    onPressed: () => openFriendSearch(context),
                    icon: const Icon(Icons.search_rounded),
                    label: Text(tr('Buscar amigos')),
                  ),
                ),
                const FriendInviteCard(),
              ],
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
                children: [
                  const FriendInviteCard(),
                  if (incoming.isNotEmpty) ...[
                    SectionTitle(trf('Solicitudes recibidas ({0})', [incoming.length])),
                    for (final f in incoming)
                      _PersonTile(
                        uid: f.otherUid,
                        subtitle: tr('Quiere ser tu amigo'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: tr('Bloquear o denunciar'),
                              icon: const Icon(Icons.more_vert_rounded),
                              onPressed: () => showBlockReport(context, f.otherUid, ''),
                            ),
                            IconButton(
                              tooltip: tr('Rechazar'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Db.removeFriendship(f.id),
                            ),
                            FilledButton(
                              onPressed: () => Db.acceptFriend(f.id),
                              style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
                              child: Text(tr('Aceptar')),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (friends.isNotEmpty) ...[
                    SectionTitle(trf('Mis amigos ({0})', [friends.length])),
                    for (final f in friends)
                      _PersonTile(
                        uid: f.otherUid,
                        onTap: () => showFriendSheet(context, f),
                      ),
                  ],
                  if (outgoing.isNotEmpty) ...[
                    SectionTitle(trf('Enviadas ({0})', [outgoing.length])),
                    for (final f in outgoing)
                      _PersonTile(
                        uid: f.otherUid,
                        subtitle: tr('Pendiente de que acepte'),
                        trailing: TextButton(
                          onPressed: () => Db.removeFriendship(f.id),
                          child: Text(tr('Cancelar')),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  final String uid;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const _PersonTile({required this.uid, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserProfile?>(
      future: ProfileCache.get(uid),
      builder: (context, snap) {
        final p = snap.data;
        final name = p?.alias ?? '…';
        final sub = subtitle ?? [if ((p?.city ?? '').isNotEmpty) p!.city].join();
        return Card(
          child: ListTile(
            leading: ProfileAvatar(profile: p, name: name, radius: 22),
            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: sub.isEmpty ? null : Text(sub),
            trailing: trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right_rounded)),
            onTap: onTap,
          ),
        );
      },
    );
  }
}

void showFriendSheet(BuildContext context, Friendship f) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: FutureBuilder<UserProfile?>(
        future: ProfileCache.get(f.otherUid),
        builder: (context, snap) {
          final p = snap.data;
          final name = p?.alias ?? '…';
          return Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ProfileAvatar(profile: p, name: name, radius: 44),
                const SizedBox(height: 10),
                Text(name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                if ((p?.city ?? '').isNotEmpty)
                  Text(p!.city, style: TextStyle(color: AppColors.muted)),
                if ((p?.bio ?? '').isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(p!.bio, textAlign: TextAlign.center),
                ],
                if (p != null && (p.cuisines.isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in p.cuisines) Chip(label: Text(tr(c))),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                FutureBuilder<TogetherStats>(
                  future: Db.togetherStats(f.otherUid),
                  builder: (context, st) {
                    final t = st.data;
                    Widget stat(String value, String label) => Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(color: AppColors.lavender, borderRadius: BorderRadius.circular(16)),
                            child: Column(children: [
                              Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
                              Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.lavenderInk)),
                            ]),
                          ),
                        );
                    return Row(
                      children: [
                        stat(t == null ? '…' : (t.since == null ? '—' : fmtSince(t.since!)), tr('amigos')),
                        const SizedBox(width: 8),
                        stat(t == null ? '…' : '${t.duels}', tr('duelos juntos')),
                        const SizedBox(width: 8),
                        stat(t == null ? '…' : '${t.placesTogether}', tr('sitios juntos')),
                      ],
                    );
                  },
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(tr('Sitios juntos: duelos, listas y reservas en las que le apuntas.'),
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: AppColors.peach, foregroundColor: AppColors.aubergine),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          final id = await expressDuelFlow(context, preselected: [f.otherUid]);
                          if (id != null && context.mounted) {
                            Navigator.push(context, MaterialPageRoute(builder: (_) => DuelScreen(listId: id)));
                          }
                        },
                        icon: const Text('⚡'),
                        label: Text(tr('Duelo exprés')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => DuelCreateScreen(initialInvites: [f.otherUid]),
                            ),
                          );
                        },
                        icon: const Icon(Icons.sports_mma_rounded),
                        label: Text(tr('Retar')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    await removeFriendFlow(context, f, name);
                  },
                  icon: const Icon(Icons.person_remove_outlined),
                  label: Text(tr('Eliminar de amigos')),
                ),
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    showBlockReport(context, f.otherUid, name);
                  },
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  icon: const Icon(Icons.block_rounded, size: 18),
                  label: Text(tr('Bloquear o denunciar')),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// Eliminar a un amigo. Si tenéis duelos sin terminar: los de dos se eliminan; en los de
/// más personas, el creador decide si se quedan sus notas (si no eres el creador, el duelo
/// sigue igual y solo el creador puede sacarle).
Future<void> removeFriendFlow(BuildContext context, Friendship f, String name) async {
  final duels = await Db.openDuelsWith(f.otherUid);
  final two = duels.where((l) => l.activeIds.length <= 2).toList();
  final many = duels.where((l) => l.activeIds.length > 2).toList();
  final mineMany = many.where((l) => l.ownerId == Db.uid).toList();
  final othersMany = many.where((l) => l.ownerId != Db.uid).toList();
  var keepRatings = true;
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(tr('Eliminar amigo')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trf('¿Quitar a {0} de tus amigos?', [name])),
              if (two.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(trf('También se eliminará el duelo que tenéis a solas: {0}.', [two.map((l) => '"${l.name}"').join(', ')])),
              ],
              if (mineMany.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(trf('Saldrá de tus duelos de grupo ({0}), que siguen con el resto.', [mineMany.map((l) => '"${l.name}"').join(', ')])),
                CheckboxListTile(
                  value: keepRatings,
                  onChanged: (v) => set(() => keepRatings = v ?? true),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Mantener las notas que ya ha puesto')),
                  subtitle: Text(tr('Si lo quitas, sus notas dejan de contar para los demás.')),
                ),
              ],
              if (othersMany.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(trf('En {0} sigue participando: solo quien creó el duelo puede sacarle.', [othersMany.map((l) => '"${l.name}"').join(', ')]),
                    style: TextStyle(fontSize: 13, color: AppColors.muted)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            child: Text(tr('Eliminar')),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return;
  try {
    for (final l in two) {
      await Db.deleteTwoPlayerDuel(l);
    }
    for (final l in mineMany) {
      await Db.removeFromDuel(l, f.otherUid, dropRatings: !keepRatings);
    }
    await Db.removeFriendship(f.id);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No se pudo guardar. Inténtalo de nuevo.'))));
    }
  }
}

/// "Bloquear o denunciar" a otra persona. Bloquear la quita de tus amigos y le impide
/// enviarte solicitudes o avisos; la denuncia la revisa el equipo de DuelsEat.
Future<void> showBlockReport(BuildContext context, String other, String name) async {
  String? reason;
  var block = true;
  final note = TextEditingController();
  final reasons = [
    ('spam', tr('Spam o publicidad')),
    ('offensive', tr('Contenido ofensivo o acoso')),
    ('impersonation', tr('Se hace pasar por otra persona')),
    ('other', tr('Otro motivo')),
  ];
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(name.isEmpty ? tr('Bloquear o denunciar') : trf('Bloquear o denunciar a {0}', [name])),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CheckboxListTile(
                value: block,
                onChanged: (v) => set(() => block = v ?? true),
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Bloquear')),
                subtitle: Text(tr('Dejáis de ser amigos y no podrá enviarte solicitudes ni avisos.')),
              ),
              const SizedBox(height: 6),
              Text(tr('Denunciar (opcional)'), style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final (k, l) in reasons)
                RadioListTile<String>(
                  value: k,
                  groupValue: reason,
                  onChanged: (v) => set(() => reason = v),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(l),
                ),
              if (reason != null)
                TextField(
                  controller: note,
                  maxLength: 500,
                  maxLines: 3,
                  decoration: InputDecoration(hintText: tr('Cuéntanos qué ha pasado (opcional)')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancelar'))),
          FilledButton(
            onPressed: (block || reason != null) ? () => Navigator.pop(ctx, true) : null,
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            child: Text(tr('Confirmar')),
          ),
        ],
      ),
    ),
  );
  if (done != true) return;
  try {
    if (reason != null) await Db.reportUser(other, reason!, note.text);
    if (block) await Db.blockUser(other);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text([
          if (block) tr('Bloqueado.'),
          if (reason != null) tr('Gracias, revisaremos la denuncia.'),
        ].join(' ')),
      ));
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No se pudo guardar. Inténtalo de nuevo.'))));
    }
  }
}

void openFriendSearch(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const FriendSearchScreen()),
    );

/// Buscar personas por alias (empieza por…) o email exacto.
class FriendSearchScreen extends StatefulWidget {
  const FriendSearchScreen({super.key});

  @override
  State<FriendSearchScreen> createState() => _FriendSearchScreenState();
}

class _FriendSearchScreenState extends State<FriendSearchScreen> {
  final _q = TextEditingController();
  late final Stream<List<Friendship>> _friendships = Db.friendshipsStream();
  Timer? _debounce;
  List<UserProfile>? _results;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  // Sin autocompletar: solo se busca al pulsar Buscar (alias exacto o email completo),
  // para que nadie pueda ir viendo quién está en la app.
  void _onChanged(String v) {
    _debounce?.cancel();
    if (_results != null || _error != null) {
      setState(() {
        _results = null;
        _error = null;
      });
    }
  }

  Future<void> _search(String v) async {
    final q = v.trim();
    if (q.length < 2) {
      setState(() => _results = null);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Db.searchUsers(q);
      if (mounted && _q.text.trim() == q) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = trf('No se pudo buscar: {0}', [e]));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Añadir amigo'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: StreamBuilder<List<Friendship>>(
            stream: _friendships,
            builder: (context, fs) {
              final byUid = {for (final f in fs.data ?? const <Friendship>[]) f.otherUid: f};
              return ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  TextField(
                    controller: _q,
                    autofocus: true,
                    onChanged: _onChanged,
                    onSubmitted: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: tr('Alias exacto o email completo'),
                      hintText: tr('p. ej. evagm o ana@example.com'),
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _loading
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : IconButton(
                              tooltip: tr('Buscar'),
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: () => _search(_q.text),
                            ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      tr('Por privacidad no hay sugerencias: escribe su alias exacto o su email completo '
                      'y pulsa Buscar. Los emails nunca se muestran.'),
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(_error!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const SizedBox(height: 12),
                  if (_results != null && _results!.isEmpty)
                    Card(
                      child: ListTile(
                        title: Text(tr('Nadie con ese alias o email')),
                        subtitle: Text(tr('Revisa que el alias sea exacto o pídele su email.')),
                      ),
                    ),
                  for (final p in _results ?? const <UserProfile>[])
                    Card(
                      child: ListTile(
                        leading: ProfileAvatar(profile: p, name: p.alias, radius: 22),
                        title: Text(p.alias, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: p.city.isEmpty ? null : Text(p.city),
                        trailing: _action(p, byUid[p.uid]),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _action(UserProfile p, Friendship? f) {
    if (f == null) {
      return FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
        onPressed: () async {
          try {
            await Db.sendFriendRequest(p.uid);
            if (mounted) showSnack(context, trf('Solicitud enviada a {0}', [p.alias]));
          } catch (e) {
            if (mounted) showSnack(context, trf('No se pudo enviar: {0}', [e]));
          }
        },
        child: Text(tr('Añadir')),
      );
    }
    if (f.isAccepted) {
      return Text(tr('Amigos ✓'), style: TextStyle(color: AppColors.mintInk, fontWeight: FontWeight.w600));
    }
    if (f.incoming) {
      return FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
        onPressed: () => Db.acceptFriend(f.id),
        child: Text(tr('Aceptar')),
      );
    }
    return Text(tr('Enviada'), style: TextStyle(color: AppColors.muted));
  }
}


/// "Invita a tus amigos a DuelsEat": tu enlace personal. Quien entra con él te manda la
/// solicitud de amistad solo (y más adelante podrá dar ventajas a los dos).
class FriendInviteCard extends StatelessWidget {
  const FriendInviteCard({super.key});

  Future<void> _share(BuildContext context) async {
    final me = Db.uid;
    final alias = (await Db.getProfile(me))?.alias ?? '';
    final msg = InviteLink.friendMessage(me, alias);
    Metrics.log(Ev.inviteShare, {'type': 'friend'});
    try {
      final r = await SharePlus.instance.share(ShareParams(text: msg));
      if (r.status != ShareResultStatus.unavailable) return;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: msg));
    if (context.mounted) showSnack(context, tr('Enlace copiado. Pégalo por WhatsApp 😉'));
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.mintSoft,
      margin: const EdgeInsets.only(top: 8, bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text('💌', style: TextStyle(fontSize: 30)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(tr('Invita a tus amigos a DuelsEat'),
                      style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: AppColors.mintInk)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(tr('Tu enlace personal: quien entre con él te mandará la solicitud de amistad al momento, sin buscaros.'),
                style: TextStyle(fontSize: 13, color: AppColors.mintInk)),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => _share(context),
              icon: const Icon(Icons.ios_share_rounded),
              label: Text(tr('Compartir mi enlace')),
            ),
          ],
        ),
      ),
    );
  }
}

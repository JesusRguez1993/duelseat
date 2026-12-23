import 'dart:async';

import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../services/db.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import 'duel_create_screen.dart';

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
      appBar: AppBar(title: const Text('Amigos')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-friends',
        onPressed: () => openFriendSearch(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Añadir amigo'),
      ),
      body: StreamBuilder<List<Friendship>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final incoming = all.where((f) => f.isPending && f.incoming).toList();
          final outgoing = all.where((f) => f.isPending && !f.incoming).toList();
          final friends = all.where((f) => f.isAccepted).toList();
          if (all.isEmpty) {
            return EmptyState(
              emoji: '👋',
              title: 'Aún no tienes amigos aquí',
              message: 'Búscalos por su alias o por su email para retaros a duelos '
                  'y compartir listas.',
              action: FilledButton.icon(
                onPressed: () => openFriendSearch(context),
                icon: const Icon(Icons.search_rounded),
                label: const Text('Buscar amigos'),
              ),
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 110),
                children: [
                  if (incoming.isNotEmpty) ...[
                    SectionTitle('Solicitudes recibidas (${incoming.length})'),
                    for (final f in incoming)
                      _PersonTile(
                        uid: f.otherUid,
                        subtitle: 'Quiere ser tu amigo',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Rechazar',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => Db.removeFriendship(f.id),
                            ),
                            FilledButton(
                              onPressed: () => Db.acceptFriend(f.id),
                              style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
                              child: const Text('Aceptar'),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (friends.isNotEmpty) ...[
                    SectionTitle('Mis amigos (${friends.length})'),
                    for (final f in friends)
                      _PersonTile(
                        uid: f.otherUid,
                        onTap: () => showFriendSheet(context, f),
                      ),
                  ],
                  if (outgoing.isNotEmpty) ...[
                    SectionTitle('Enviadas (${outgoing.length})'),
                    for (final f in outgoing)
                      _PersonTile(
                        uid: f.otherUid,
                        subtitle: 'Pendiente de que acepte',
                        trailing: TextButton(
                          onPressed: () => Db.removeFriendship(f.id),
                          child: const Text('Cancelar'),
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
                if (p != null && (p.cuisines.isNotEmpty || p.budget.isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (p.budget.isNotEmpty) Chip(label: Text(p.budget)),
                      for (final c in p.cuisines) Chip(label: Text(c)),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton.icon(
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
                  label: Text('Retar a $name'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final ok = await confirmDialog(context,
                        title: 'Eliminar amigo',
                        message: '¿Quitar a $name de tus amigos?',
                        confirm: 'Eliminar',
                        destructive: true);
                    if (ok) await Db.removeFriendship(f.id);
                  },
                  icon: const Icon(Icons.person_remove_outlined),
                  label: const Text('Eliminar de amigos'),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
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
      if (mounted) setState(() => _error = 'No se pudo buscar: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Añadir amigo')),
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
                      labelText: 'Alias exacto o email completo',
                      hintText: 'p. ej. evagm o eva@gmail.com',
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
                              tooltip: 'Buscar',
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: () => _search(_q.text),
                            ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text(
                      'Por privacidad no hay sugerencias: escribe su alias exacto o su email completo '
                      'y pulsa Buscar. Los emails nunca se muestran.',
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
                    const Card(
                      child: ListTile(
                        title: Text('Nadie con ese alias o email'),
                        subtitle: Text('Revisa que el alias sea exacto o pídele su email.'),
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
            if (mounted) showSnack(context, 'Solicitud enviada a ${p.alias}');
          } catch (e) {
            if (mounted) showSnack(context, 'No se pudo enviar: $e');
          }
        },
        child: const Text('Añadir'),
      );
    }
    if (f.isAccepted) {
      return Text('Amigos ✓', style: TextStyle(color: AppColors.mintInk, fontWeight: FontWeight.w600));
    }
    if (f.incoming) {
      return FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 40)),
        onPressed: () => Db.acceptFriend(f.id),
        child: const Text('Aceptar'),
      );
    }
    return Text('Enviada', style: TextStyle(color: AppColors.muted));
  }
}

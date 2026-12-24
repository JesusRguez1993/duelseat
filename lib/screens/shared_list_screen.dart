import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../models/food_list.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../widgets/invite_card.dart';
import '../widgets/community_score.dart';
import '../widgets/restaurant_contact.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';

class SharedListScreen extends StatefulWidget {
  final String listId;
  const SharedListScreen({super.key, required this.listId});

  @override
  State<SharedListScreen> createState() => _SharedListScreenState();
}

class _SharedListScreenState extends State<SharedListScreen>
    with SingleTickerProviderStateMixin {
  late final Stream<FoodList?> _listStream = Db.listStream(widget.listId);
  late final Stream<List<Restaurant>> _restaurants =
      Db.listRestaurantsStream(widget.listId);
  late final Stream<List<Rating>> _ratings = Db.allListRatingsStream(widget.listId);
  late final TabController _tabs = TabController(length: 2, vsync: this);

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final visited = _tabs.index == 1;
    final draft = await Navigator.push<RestaurantDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantFormScreen(
          title: visited ? 'Restaurante visitado' : 'Restaurante pendiente',
          askDate: visited,
        ),
      ),
    );
    if (draft == null) return;
    final same = await Db.findInList(widget.listId, draft);
    if (same != null) {
      if (mounted) showSnack(context, '"${same.name}" ya está en esta lista.');
      return;
    }
    await Db.addListRestaurant(widget.listId, draft, visited: visited);
  }

  Future<void> _rate(Restaurant r, Rating? mine) async {
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: r.name,
          categories: defaultCategories,
          initial: mine?.scores,
          note: 'En las listas compartidas todos los miembros ven las notas.',
        ),
      ),
    );
    if (scores == null) return;
    if (!r.visited) {
      await Db.updateListRestaurant(widget.listId, r.id, {
        'status': 'visited',
        'visitedAt': Timestamp.fromDate(DateTime.now()),
      });
    }
    await Db.saveListRating(widget.listId, r, scores);
  }

  void _actions(FoodList l, Restaurant r, List<Rating> ratings) {
    final me = Db.uid;
    final mine = ratings.where((x) => x.uid == me).firstOrNull;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(r.name,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                subtitle: Text([
                  if (r.subtitle.isNotEmpty) r.subtitle,
                  'Añadido por ${l.alias(r.proposedBy ?? '')}',
                  if (r.notes.isNotEmpty) r.notes,
                ].join('\n')),
              ),
              if (RestaurantContact.hasAny(r)) ...[
                const Divider(),
                RestaurantContact(r, source: 'shared_list'),
                CommunityScore(r.osmId),
              ],
              if (ratings.isNotEmpty) ...[
                const Divider(),
                for (final x in ratings)
                  ListTile(
                    dense: true,
                    leading: UserAvatar(uid: x.uid, name: l.alias(x.uid), radius: 14),
                    title: Text(l.alias(x.uid)),
                    trailing: ScoreBadge(x.average),
                  ),
                const Divider(),
              ],
              ListTile(
                leading: const Icon(Icons.star_outline_rounded),
                title: Text(mine == null
                    ? (r.visited ? 'Valorar' : 'Marcar como visitado y valorar')
                    : 'Cambiar mi valoración'),
                onTap: () {
                  Navigator.pop(ctx);
                  _rate(r, mine);
                },
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Editar datos'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final draft = await Navigator.push<RestaurantDraft>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RestaurantFormScreen(
                          title: 'Editar restaurante', initial: r, askDate: r.visited),
                    ),
                  );
                  if (draft != null) {
                    await Db.updateListRestaurant(widget.listId, r.id, draft.toMap());
                  }
                },
              ),
              if (r.visited)
                ListTile(
                  leading: const Icon(Icons.undo),
                  title: const Text('Volver a pendientes'),
                  onTap: () {
                    Navigator.pop(ctx);
                    Db.updateListRestaurant(widget.listId, r.id, {'status': 'pending'});
                  },
                ),
              if (r.proposedBy == me || l.ownerId == me)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Eliminar'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final ok = await confirmDialog(context,
                        title: 'Eliminar restaurante',
                        message: '¿Eliminar "${r.name}" de la lista?',
                        confirm: 'Eliminar',
                        destructive: true);
                    if (ok) await Db.deleteListRestaurant(l, r.id);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _menu(FoodList l, String action) async {
    switch (action) {
      case 'rename':
        final name = await textDialog(context,
            title: 'Renombrar lista', initial: l.name, confirm: 'Guardar');
        if (name != null) await Db.renameList(l.id, name);
        break;
      case 'leave':
        final ok = await confirmDialog(context,
            title: 'Salir de la lista',
            message: 'Dejarás de ver "${l.name}".',
            confirm: 'Salir',
            destructive: true);
        if (!ok) return;
        await Db.leaveList(l.id);
        if (mounted) Navigator.pop(context);
        break;
      case 'delete':
        final ok = await confirmDialog(context,
            title: 'Eliminar lista',
            message: 'Se borrará "${l.name}" para todos los miembros.',
            confirm: 'Eliminar',
            destructive: true);
        if (!ok) return;
        if (mounted) Navigator.pop(context);
        await Db.deleteList(l);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FoodList?>(
      stream: _listStream,
      builder: (context, ls) {
        if (ls.hasError) return const MessageScaffold('No tienes acceso a esta lista.');
        if (ls.connectionState == ConnectionState.waiting) {
          return const LoadingScaffold();
        }
        final l = ls.data;
        if (l == null) return const MessageScaffold('Esta lista ya no existe.');
        final me = Db.uid;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.name),
            actions: [
              PopupMenuButton<String>(
                onSelected: (a) => _menu(l, a),
                itemBuilder: (_) => [
                  if (l.ownerId == me)
                    const PopupMenuItem(value: 'rename', child: Text('Renombrar')),
                  if (l.ownerId != me)
                    const PopupMenuItem(value: 'leave', child: Text('Salir de la lista')),
                  if (l.ownerId == me)
                    const PopupMenuItem(value: 'delete', child: Text('Eliminar lista')),
                ],
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              tabs: const [Tab(text: 'Pendientes'), Tab(text: 'Visitados')],
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'fab-shared',
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('Añadir'),
          ),
          body: StreamBuilder<List<Restaurant>>(
            stream: _restaurants,
            builder: (context, rs) {
              return StreamBuilder<List<Rating>>(
                stream: _ratings,
                builder: (context, rt) {
                  if (!rs.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final all = rs.data!;
                  final ratings = rt.data ?? const <Rating>[];
                  final pending = all.where((r) => !r.visited).toList()
                    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
                  final visited = all.where((r) => r.visited).toList()
                    ..sort((a, b) => (b.visitedAt ?? DateTime(2000))
                        .compareTo(a.visitedAt ?? DateTime(2000)));
                  return TabBarView(
                    controller: _tabs,
                    children: [
                      _list(l, pending, ratings, header: true),
                      _list(l, visited, ratings),
                    ],
                  );
                },
              );
            },
          ),
        );
      },
    );
  }

  Widget _list(FoodList l, List<Restaurant> items, List<Rating> ratings,
      {bool header = false}) {
    final me = Db.uid;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: [
        if (header) ...[
          InviteCard(
            code: l.inviteCode,
            text: 'Compártelo para que se unan a la lista.',
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final uid in l.memberIds)
                Chip(
                  avatar: UserAvatar(uid: uid, name: l.alias(uid), radius: 12),
                  label: Text(l.alias(uid)),
                ),
            ],
          ),
        ],
        if (items.isEmpty)
          const EmptyState(
            emoji: '🍜',
            title: 'Nada por aquí',
            message: 'Añade restaurantes con el botón +',
            inList: true,
          ),
        for (final r in items) _tile(l, r, ratings, me),
      ],
    );
  }

  Widget _tile(FoodList l, Restaurant r, List<Rating> allRatings, String me) {
    final ratings = allRatings.where((x) => x.restaurantId == r.id).toList();
    final avg = averageOf(ratings.map((x) => x.average));
    final sub = [
      if (r.subtitle.isNotEmpty) r.subtitle,
      if (r.visited && r.visitedAt != null) fmtDate(r.visitedAt),
      'por ${l.alias(r.proposedBy ?? '')}',
    ].join(' · ');
    return Card(
      child: ListTile(
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(sub),
        trailing: r.visited ? ScoreBadge(avg) : const Icon(Icons.chevron_right),
        onTap: () => _actions(l, r, ratings),
      ),
    );
  }
}

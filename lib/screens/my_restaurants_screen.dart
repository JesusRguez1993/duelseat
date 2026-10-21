import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';

/// Restaurantes personales: pendientes y visitados (con tu valoración).
class MyRestaurantsScreen extends StatefulWidget {
  const MyRestaurantsScreen({super.key});

  @override
  State<MyRestaurantsScreen> createState() => _MyRestaurantsScreenState();
}

class _MyRestaurantsScreenState extends State<MyRestaurantsScreen>
    with SingleTickerProviderStateMixin {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();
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
    if (draft == null || !mounted) return;
    final id = await Db.addMyRestaurant(draft, visited: visited);
    if (visited && mounted) {
      await _rate(Restaurant(id: id, name: draft.name));
    }
  }

  Future<void> _rate(Restaurant r) async {
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: r.name,
          categories: defaultCategories,
          initial: r.scores.isEmpty ? null : r.scores,
        ),
      ),
    );
    if (scores == null) return;
    await Db.updateMyRestaurant(r.id, {
      'scores': scores,
      'status': 'visited',
      if (r.visitedAt == null) 'visitedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  Future<void> _edit(Restaurant r) async {
    final draft = await Navigator.push<RestaurantDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantFormScreen(
          title: 'Editar restaurante',
          initial: r,
          askDate: r.visited,
        ),
      ),
    );
    if (draft == null) return;
    await Db.updateMyRestaurant(r.id, draft.toMap());
  }

  void _actions(Restaurant r) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.name,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: r.notes.isEmpty ? null : Text(r.notes),
            ),
            ListTile(
              leading: const Icon(Icons.star_outline_rounded),
              title: Text(r.visited ? 'Cambiar valoración' : 'Marcar como visitado y valorar'),
              onTap: () {
                Navigator.pop(ctx);
                _rate(r);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Editar datos'),
              onTap: () {
                Navigator.pop(ctx);
                _edit(r);
              },
            ),
            if (r.visited)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Volver a pendientes'),
                onTap: () {
                  Navigator.pop(ctx);
                  Db.updateMyRestaurant(r.id, {'status': 'pending'});
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Eliminar'),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await confirmDialog(context,
                    title: 'Eliminar restaurante',
                    message: '¿Seguro que quieres eliminar "${r.name}"?',
                    confirm: 'Eliminar',
                    destructive: true);
                if (ok) await Db.deleteMyRestaurant(r.id);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis sitios'),
        bottom: TabBar(
          controller: _tabs,
          tabs: const [Tab(text: 'Pendientes'), Tab(text: 'Visitados')],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-mine',
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(_tabs.index == 0 ? 'Pendiente' : 'Visitado'),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Error: ${snap.error}'));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final pending = all.where((r) => !r.visited).toList()
            ..sort((a, b) => (b.createdAt ?? DateTime.now())
                .compareTo(a.createdAt ?? DateTime.now()));
          final visited = all.where((r) => r.visited).toList()
            ..sort((a, b) => (b.visitedAt ?? DateTime(2000))
                .compareTo(a.visitedAt ?? DateTime(2000)));
          return TabBarView(
            controller: _tabs,
            children: [
              pending.isEmpty
                  ? const EmptyState(
                      emoji: '📝',
                      title: 'Nada pendiente',
                      message: 'Apunta aquí los sitios a los que quieres ir.')
                  : _list(pending),
              visited.isEmpty
                  ? const EmptyState(
                      emoji: '🍽️',
                      title: 'Aún no has valorado ninguno',
                      message: 'Cuando vayas a un sitio, márcalo como visitado y ponle nota.')
                  : _list(visited),
            ],
          );
        },
      ),
    );
  }

  Widget _list(List<Restaurant> items) {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      itemCount: items.length,
      itemBuilder: (context, i) {
        final r = items[i];
        final sub = [
          if (r.subtitle.isNotEmpty) r.subtitle,
          if (r.visited && r.visitedAt != null) fmtDate(r.visitedAt),
        ].join(' · ');
        return Card(
          child: ListTile(
            title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: sub.isEmpty ? null : Text(sub),
            trailing: r.visited
                ? ScoreBadge(r.average)
                : IconButton(
                    tooltip: 'Marcar como visitado',
                    icon: const Icon(Icons.check_circle_outline),
                    onPressed: () => _rate(r),
                  ),
            onTap: () => _actions(r),
          ),
        );
      },
    );
  }
}

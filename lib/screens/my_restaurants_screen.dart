import 'package:flutter/material.dart';

import 'reservations_screen.dart';

import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'join_flow.dart';
import 'lists_screen.dart';
import 'map_screen.dart';
import 'visit_inbox_screen.dart';
import 'my_restaurant_actions.dart';

/// Mis sitios: Quiero ir · Visitados · Favoritos · Listas compartidas.
/// Un sitio puede estar a la vez en varios (p. ej. visitado y "quiero volver").
class MyRestaurantsScreen extends StatefulWidget {
  const MyRestaurantsScreen({super.key});

  @override
  State<MyRestaurantsScreen> createState() => _MyRestaurantsScreenState();
}

class _MyRestaurantsScreenState extends State<MyRestaurantsScreen> {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();
  late final Stream<bool> _canPreload = Db.canPreloadStream();

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mis sitios'),
          actions: [
            IconButton(
              tooltip: 'Reservas',
              icon: const Icon(Icons.event_available_rounded),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const ReservationsScreen())),
            ),
            StreamBuilder<bool>(
              stream: _canPreload,
              builder: (context, snap) => snap.data == true
                  ? IconButton(
                      tooltip: 'Precarga de visitas',
                      icon: const Icon(Icons.fact_check_outlined),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const VisitInboxScreen()),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            IconButton(
              tooltip: 'Ver en el mapa',
              icon: const Icon(Icons.map_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MapScreen()),
              ),
            ),
            IconButton(
              tooltip: 'Unirme a una lista con código',
              icon: const Icon(Icons.group_add_outlined),
              onPressed: () => joinWithCodeFlow(context),
            ),
            const SizedBox(width: 6),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Quiero ir'),
              Tab(text: 'Visitados'),
              Tab(text: 'Favoritos'),
              Tab(text: 'Listas compartidas'),
            ],
          ),
        ),
        body: StreamBuilder<List<Restaurant>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
            final all = snap.data;
            return TabBarView(
              children: [
                _PlacesTab(
                  places: all?.where((r) => r.wantToGo).toList(),
                  kind: _Kind.want,
                ),
                _PlacesTab(
                  places: all?.where((r) => r.visited).toList(),
                  kind: _Kind.visited,
                ),
                _PlacesTab(
                  places: all?.where((r) => r.visited && r.favorite).toList(),
                  kind: _Kind.favorite,
                ),
                const ListsScreen(embedded: true),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _Kind { want, visited, favorite }

class _PlacesTab extends StatefulWidget {
  final List<Restaurant>? places;
  final _Kind kind;
  const _PlacesTab({required this.places, required this.kind});

  @override
  State<_PlacesTab> createState() => _PlacesTabState();
}

class _PlacesTabState extends State<_PlacesTab> with AutomaticKeepAliveClientMixin {
  String _sort = 'recent';

  @override
  bool get wantKeepAlive => true;

  List<Restaurant> _sorted(List<Restaurant> items) {
    final list = [...items];
    switch (_sort) {
      case 'score':
        list.sort((a, b) => (b.average ?? -1).compareTo(a.average ?? -1));
      case 'visits':
        list.sort((a, b) => b.visitCount.compareTo(a.visitCount));
      case 'name':
        list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      default:
        list.sort((a, b) {
          final da = widget.kind == _Kind.want ? a.createdAt : a.lastVisit;
          final db = widget.kind == _Kind.want ? b.createdAt : b.lastVisit;
          return (db ?? DateTime(2000)).compareTo(da ?? DateTime(2000));
        });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final places = widget.places;
    final fab = switch (widget.kind) {
      _Kind.want => FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => addMyRestaurant(context, visited: false),
          icon: const Icon(Icons.bookmark_add_outlined),
          label: const Text('Quiero ir'),
        ),
      _Kind.visited => FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => addMyRestaurant(context, visited: true),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Añadir visitado'),
        ),
      _Kind.favorite => null,
    };
    Widget body;
    if (places == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (places.isEmpty) {
      body = switch (widget.kind) {
        _Kind.want => const EmptyState(
            emoji: '🔖',
            title: 'Nada en "Quiero ir"',
            message: 'Guarda aquí los sitios a los que quieres ir. '
                'Cuando vayas, pulsa "He ido" y pasará a Visitados.'),
        _Kind.visited => const EmptyState(
            emoji: '🍽️',
            title: 'Aún no has visitado ninguno',
            message: 'Añade un sitio en el que ya hayas estado, o pulsa "He ido" en uno de "Quiero ir".'),
        _Kind.favorite => const EmptyState(
            emoji: '❤️',
            title: 'Sin favoritos',
            message: 'Abre un sitio visitado y márcalo como favorito.'),
      };
    } else {
      final sortOptions = <(String, String)>[
        ('recent', widget.kind == _Kind.want ? 'Recientes' : 'Última visita'),
        if (widget.kind != _Kind.want) ('score', 'Nota'),
        if (widget.kind != _Kind.want) ('visits', 'Visitas'),
        ('name', 'Nombre'),
      ];
      final list = _sorted(places);
      body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 110),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (v, l) in sortOptions)
                    ChoiceChip(
                      label: Text(l),
                      selected: _sort == v,
                      onSelected: (_) => setState(() => _sort = v),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              for (final r in list) _PlaceTile(r, kind: widget.kind),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: fab,
      body: body,
    );
  }
}

class _PlaceTile extends StatelessWidget {
  final Restaurant r;
  final _Kind kind;
  const _PlaceTile(this.r, {required this.kind});

  @override
  Widget build(BuildContext context) {
    final sub = [
      if (r.subtitle.isNotEmpty) r.subtitle,
      if (r.visited && kind != _Kind.want)
        '${r.visitCount} ${r.visitCount == 1 ? 'visita' : 'visitas'}'
            '${r.lastVisit != null ? ' · ${fmtDate(r.lastVisit)}' : ''}',
      if (kind == _Kind.want && r.visited) 'Para volver',
    ].join(' · ');
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: r.favorite ? Color(0xFFFFE3EC) : AppColors.peachSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            r.favorite
                ? Icons.favorite_rounded
                : (r.hasLocation ? Icons.place_rounded : Icons.restaurant_rounded),
            color: r.favorite ? const Color(0xFFD6336C) : const Color(0xFFB4532A),
          ),
        ),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: sub.isEmpty ? null : Text(sub),
        trailing: kind == _Kind.want
            ? TextButton(
                onPressed: () => r.visited ? addRepeatVisit(context, r) : markVisited(context, r),
                child: Text(r.visited ? 'He vuelto' : 'He ido'),
              )
            : ScoreBadge(r.average),
        onTap: () => showMyRestaurantSheet(context, r),
      ),
    );
  }
}

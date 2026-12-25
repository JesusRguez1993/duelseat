import 'package:flutter/material.dart';

import 'reservations_screen.dart';

import '../models/restaurant.dart';
import '../logic/geo.dart';
import '../services/location_service.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'join_flow.dart';
import 'lists_screen.dart';
import 'map_screen.dart';
import 'duplicates_screen.dart';
import 'visit_inbox_screen.dart';
import 'my_restaurant_actions.dart';
import '../l10n/i18n.dart';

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
          title: Text(tr('Mis sitios')),
          actions: [
            IconButton(
              tooltip: tr('Reservas'),
              icon: const Icon(Icons.event_available_rounded),
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => const ReservationsScreen())),
            ),
            StreamBuilder<bool>(
              stream: _canPreload,
              builder: (context, snap) => snap.data == true
                  ? IconButton(
                      tooltip: tr('Precarga de visitas'),
                      icon: const Icon(Icons.fact_check_outlined),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const VisitInboxScreen()),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            IconButton(
              tooltip: tr('Ver en el mapa'),
              icon: const Icon(Icons.map_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MapScreen()),
              ),
            ),
            IconButton(
              tooltip: tr('Unirme a una lista con código'),
              icon: const Icon(Icons.group_add_outlined),
              onPressed: () => joinWithCodeFlow(context),
            ),
            const SizedBox(width: 6),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: tr('Quiero ir')),
              Tab(text: tr('Visitados')),
              Tab(text: tr('Favoritos')),
              Tab(text: tr('Listas compartidas')),
            ],
          ),
        ),
        body: StreamBuilder<List<Restaurant>>(
          stream: _stream,
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text(trf('Error: {0}', [snap.error])));
            final all = snap.data;
            final dups = all == null ? 0 : Db.duplicateGroups(all).length;
            return TabBarView(
              children: [
                _PlacesTab(
                  places: all?.where((r) => r.wantToGo).toList(),
                  kind: _Kind.want,
                  dups: dups,
                ),
                _PlacesTab(
                  places: all?.where((r) => r.visited).toList(),
                  kind: _Kind.visited,
                  dups: dups,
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
  final int dups;
  const _PlacesTab({required this.places, required this.kind, this.dups = 0});

  @override
  State<_PlacesTab> createState() => _PlacesTabState();
}

class _PlacesTabState extends State<_PlacesTab> with AutomaticKeepAliveClientMixin {
  String _sort = 'recent';
  String _group = 'none'; // none · city · cuisine
  LatLng? _here = LocationService.last;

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
      case 'near':
        final h = _here;
        double d(Restaurant r) =>
            h == null || !r.hasLocation ? 1e9 : distanceKm(h.lat, h.lng, r.lat!, r.lng!);
        list.sort((a, b) => d(a).compareTo(d(b)));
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
          label: Text(tr('Quiero ir')),
        ),
      _Kind.visited => FloatingActionButton.extended(
          heroTag: null,
          onPressed: () => addMyRestaurant(context, visited: true),
          icon: const Icon(Icons.add_rounded),
          label: Text(tr('Añadir visitado')),
        ),
      _Kind.favorite => null,
    };
    Widget body;
    if (places == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (places.isEmpty) {
      body = switch (widget.kind) {
        _Kind.want => EmptyState(
            emoji: '🔖',
            title: tr('Nada en "Quiero ir"'),
            message: tr('Guarda aquí los sitios a los que quieres ir. '
                'Cuando vayas, pulsa "He ido" y pasará a Visitados.')),
        _Kind.visited => EmptyState(
            emoji: '🍽️',
            title: tr('Aún no has visitado ninguno'),
            message: tr('Añade un sitio en el que ya hayas estado, o pulsa "He ido" en uno de "Quiero ir".')),
        _Kind.favorite => EmptyState(
            emoji: '❤️',
            title: tr('Sin favoritos'),
            message: tr('Abre un sitio visitado y márcalo como favorito.')),
      };
    } else {
      final sortOptions = <(String, String)>[
        ('recent', widget.kind == _Kind.want ? 'Recientes' : 'Última visita'),
        if (widget.kind != _Kind.want) ('score', 'Nota'),
        if (widget.kind != _Kind.want) ('visits', 'Visitas'),
        ('name', 'Nombre'),
        ('near', 'Cerca'),
      ];
      final list = _sorted(places);
      // Agrupar por ciudad o por cocina (grupos en orden alfabético, "Sin…" al final).
      final groups = <String, List<Restaurant>>{};
      if (_group != 'none') {
        for (final r in list) {
          final k = _group == 'city'
              ? (r.zone.trim().isEmpty ? 'Sin ciudad' : r.zone.trim())
              : (r.cuisine.trim().isEmpty ? 'Sin cocina' : r.cuisine.trim());
          (groups[k] ??= []).add(r);
        }
      }
      final keys = groups.keys.toList()
        ..sort((a, b) {
          final sa = a.startsWith('Sin '), sb = b.startsWith('Sin ');
          if (sa != sb) return sa ? 1 : -1;
          return a.toLowerCase().compareTo(b.toLowerCase());
        });
      String? km(Restaurant r) => _sort == 'near' && _here != null && r.hasLocation
          ? fmtDistance(distanceKm(_here!.lat, _here!.lng, r.lat!, r.lng!))
          : null;
      body = Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 110),
            children: [
              if (widget.dups > 0)
                Card(
                  color: AppColors.peachSoft,
                  child: ListTile(
                    leading: const Icon(Icons.content_copy_rounded),
                    title: Text(
                        '${widget.dups} posible${widget.dups == 1 ? '' : 's'} repetido${widget.dups == 1 ? '' : 's'}',
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(tr('Revísalos y decide si fusionarlos')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => const DuplicatesScreen())),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (v, l) in sortOptions)
                    ChoiceChip(
                      label: Text(l),
                      selected: _sort == v,
                      onSelected: (_) async {
                        if (v == 'near' && _here == null) {
                          final h = await LocationService.current();
                          if (!mounted) return;
                          if (h == null) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                                content: Text(tr('Activa la ubicación para ordenar por cercanía.'))));
                            return;
                          }
                          _here = h;
                        }
                        setState(() => _sort = v);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(tr('Agrupar:'), style: TextStyle(color: AppColors.muted)),
                  for (final (v, l) in const [('none', 'No'), ('city', 'Ciudad'), ('cuisine', 'Cocina')])
                    ChoiceChip(
                      label: Text(l),
                      selected: _group == v,
                      onSelected: (_) => setState(() => _group = v),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (_group == 'none')
                for (final r in list) _PlaceTile(r, kind: widget.kind, km: km(r))
              else
                for (final k in keys) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                    child: Text('$k · ${groups[k]!.length}',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, color: AppColors.aubergineSoft)),
                  ),
                  for (final r in groups[k]!) _PlaceTile(r, kind: widget.kind, km: km(r)),
                ],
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
  final String? km;
  const _PlaceTile(this.r, {required this.kind, this.km});

  @override
  Widget build(BuildContext context) {
    final sub = [
      if (km != null) km!,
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
                child: Text(r.visited ? tr('He vuelto') : tr('He ido')),
              )
            : ScoreBadge(r.average),
        onTap: () => showMyRestaurantSheet(context, r),
      ),
    );
  }
}

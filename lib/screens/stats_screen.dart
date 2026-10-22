import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/star_rating.dart';
import 'my_restaurant_actions.dart';

/// Mis stats: los restaurantes ya visitados, con sus notas y estadísticas.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();
  String _sort = 'date';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mis stats')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-stats',
        onPressed: () => addMyRestaurant(context, visited: true),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Añadir visitado'),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final visited = snap.data!.where((r) => r.visited).toList();
          if (visited.isEmpty) {
            return const EmptyState(
              emoji: '📊',
              title: 'Aún sin estadísticas',
              message: 'Cuando valores los sitios a los que vas, aquí verás tus notas, '
                  'tus favoritos y tus medias por apartado.',
            );
          }
          final now = DateTime.now();
          final thisMonth = visited
              .where((r) =>
                  r.visitedAt != null &&
                  r.visitedAt!.year == now.year &&
                  r.visitedAt!.month == now.month)
              .length;
          final avg = averageOf(visited.map((r) => r.average));
          final top = [...visited.where((r) => r.average != null)]
            ..sort((a, b) => b.average!.compareTo(a.average!));
          final cats = {
            for (final c in defaultCategories)
              c: averageOf(visited.map((r) => r.scores[c.id])),
          }..removeWhere((_, v) => v == null);
          final cuisines = <String, int>{};
          for (final r in visited) {
            final c = r.cuisine.trim();
            if (c.isNotEmpty) cuisines[c] = (cuisines[c] ?? 0) + 1;
          }
          final topCuisine = cuisines.entries.isEmpty
              ? null
              : (cuisines.entries.toList()..sort((a, b) => b.value - a.value)).first;

          final list = [...visited];
          if (_sort == 'score') {
            list.sort((a, b) => (b.average ?? -1).compareTo(a.average ?? -1));
          } else {
            list.sort((a, b) => (b.visitedAt ?? DateTime(2000))
                .compareTo(a.visitedAt ?? DateTime(2000)));
          }

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 110),
                children: [
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.9,
                    children: [
                      _StatTile('Visitados', '${visited.length}', AppColors.lavender, AppColors.lavenderInk),
                      _StatTile('Nota media', fmtScore(avg), AppColors.peachSoft, AppColors.peachInk),
                      _StatTile('Este mes', '$thisMonth', AppColors.mintSoft, AppColors.mintInk),
                      _StatTile('Cocina favorita', topCuisine?.key ?? '—', Colors.white, AppColors.muted),
                    ],
                  ),
                  if (top.isNotEmpty) ...[
                    const SectionTitle('Tu podio'),
                    Card(
                      child: Column(
                        children: [
                          for (var i = 0; i < top.length && i < 3; i++)
                            ListTile(
                              leading: Text(['🥇', '🥈', '🥉'][i],
                                  style: const TextStyle(fontSize: 26)),
                              title: Text(top[i].name,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: top[i].subtitle.isEmpty ? null : Text(top[i].subtitle),
                              trailing: ScoreBadge(top[i].average),
                              onTap: () => showMyRestaurantSheet(context, top[i]),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (cats.isNotEmpty) ...[
                    const SectionTitle('Tus medias por apartado'),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          children: [
                            for (final e in cats.entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                child: Row(
                                  children: [
                                    Expanded(child: Text(e.key.name)),
                                    StarRating(value: e.value, size: 20),
                                    const SizedBox(width: 10),
                                    SizedBox(
                                      width: 32,
                                      child: Text(fmtScore(e.value),
                                          textAlign: TextAlign.end,
                                          style: const TextStyle(fontWeight: FontWeight.w700)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  SectionTitle(
                    'Todos los visitados',
                    trailing: SegmentedButton<String>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: const [
                        ButtonSegment(value: 'date', label: Text('Fecha')),
                        ButtonSegment(value: 'score', label: Text('Nota')),
                      ],
                      selected: {_sort},
                      onSelectionChanged: (s) => setState(() => _sort = s.first),
                    ),
                  ),
                  for (final r in list)
                    Card(
                      child: ListTile(
                        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text([
                          if (r.subtitle.isNotEmpty) r.subtitle,
                          if (r.visitedAt != null) fmtDate(r.visitedAt),
                        ].join(' · ')),
                        trailing: ScoreBadge(r.average),
                        onTap: () => showMyRestaurantSheet(context, r),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color background;
  final Color labelColor;
  const _StatTile(this.label, this.value, this.background, this.labelColor);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(20),
          border: background == Colors.white ? Border.all(color: AppColors.border) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(label, style: TextStyle(fontSize: 13, color: labelColor)),
            const SizedBox(height: 2),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          ],
        ),
      );
}

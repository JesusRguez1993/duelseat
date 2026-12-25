import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/rating_progress.dart';
import '../widgets/star_rating.dart';
import 'my_restaurant_actions.dart';
import '../l10n/i18n.dart';

/// Mis stats: los restaurantes ya visitados, con sus notas y estadísticas.
class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mis stats'))),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-stats',
        onPressed: () => addMyRestaurant(context, visited: true),
        icon: const Icon(Icons.add_rounded),
        label: Text(tr('Añadir visitado')),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(trf('Error: {0}', [snap.error])));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final visited = snap.data!.where((r) => r.visited).toList();
          if (visited.isEmpty) {
            return EmptyState(
              emoji: '📊',
              title: tr('Aún sin estadísticas'),
              message: tr('Cuando valores los sitios a los que vas, aquí verás tus notas, '
                  'tus favoritos y tus medias por apartado.'),
            );
          }
          final now = DateTime.now();
          // Visitas (no sitios añadidos) cuya fecha cae en este mes.
          final allVisits = [
            for (final r in visited)
              ...(r.visitDates.isNotEmpty
                  ? r.visitDates
                  : [if (r.visitedAt != null) r.visitedAt!]),
          ];
          final thisMonth = allVisits
              .where((d) => d.year == now.year && d.month == now.month)
              .length;
          final changed = [
            for (final r in visited)
              if (ratingDelta(r) case final d? when d.abs() >= 0.05) (r, d)
          ]..sort((a, b) => b.$2.abs().compareTo(a.$2.abs()));
          final repeated = [...visited.where((r) => r.visitCount > 1)]
            ..sort((a, b) => b.visitCount.compareTo(a.visitCount));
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
                      _StatTile(tr('Sitios visitados'), '${visited.length}', AppColors.lavender, AppColors.lavenderInk),
                      _StatTile(tr('Nota media'), fmtScore(avg), AppColors.peachSoft, AppColors.peachInk),
                      _StatTile(tr('Visitas este mes'), '$thisMonth', AppColors.mintSoft, AppColors.mintInk),
                      _StatTile(tr('Visitas en total'), '${allVisits.length}', AppColors.surface, AppColors.muted),
                    ],
                  ),
                  if (top.isNotEmpty) ...[
                    SectionTitle(tr('Tu podio')),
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
                    SectionTitle(tr('Tus medias por apartado')),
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
                  if (repeated.isNotEmpty) ...[
                    SectionTitle(tr('Los que más repites')),
                    Card(
                      child: Column(
                        children: [
                          for (final r in repeated.take(5))
                            ListTile(
                              title: Text(r.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text('${r.visitCount} visitas'
                                  '${r.lastVisit != null ? ' · última el ${fmtDate(r.lastVisit)}' : ''}'),
                              trailing: ScoreBadge(r.average),
                              onTap: () => showMyRestaurantSheet(context, r),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (changed.isNotEmpty) ...[
                    SectionTitle(tr('Cómo cambian tus notas')),
                    Card(
                      child: Column(
                        children: [
                          for (final (r, d) in changed.take(5))
                            ListTile(
                              title: Text(r.name,
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              subtitle: Text(
                                  trf('{0} → {1} en {2} visitas', [fmtScore(r.timeline.firstWhere((e) => e.average != null).average), fmtScore(r.average), r.visitCount])),
                              trailing: Text(
                                '${d >= 0 ? '▲' : '▼'} ${fmtScore(d.abs())}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: d >= 0 ? AppColors.mintInk : Color(0xFFB3261E),
                                ),
                              ),
                              onTap: () => showMyRestaurantSheet(context, r),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (topCuisine != null) ...[
                    SectionTitle(tr('Tus cocinas')),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in (cuisines.entries.toList()
                              ..sort((a, b) => b.value - a.value))
                            .take(8))
                          Chip(label: Text('${e.key} · ${e.value}')),
                      ],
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
          border: background == AppColors.surface ? Border.all(color: AppColors.border) : null,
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

import 'package:flutter/material.dart';

import '../logic/awards.dart';
import '../logic/duel_scoring.dart';
import '../models/food_list.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../services/metrics.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'results_story_screen.dart';
import '../l10n/i18n.dart';

/// Resultados de un duelo terminado. Solo muestra medias, nunca la nota
/// concreta que cada persona puso a cada restaurante.
class DuelResultsScreen extends StatefulWidget {
  final FoodList duel;
  const DuelResultsScreen({super.key, required this.duel});

  @override
  State<DuelResultsScreen> createState() => _DuelResultsScreenState();
}

class _DuelResultsScreenState extends State<DuelResultsScreen> {
  String? _voucherAnswer;

  /// Prueba de interés: el bono aún no se vende; medimos si la gente lo usaría.
  Widget _voucherCard() {
    final answered = _voucherAnswer != null;
    void answer(String a) {
      setState(() => _voucherAnswer = a);
      Metrics.log(Ev.voucherInterest, {
        'answer': a,
        'participants': d.memberIds.length,
      });
    }

    return Card(
      color: AppColors.peachSoft,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.card_giftcard_rounded, color: AppColors.peachInk),
                SizedBox(width: 8),
                Expanded(
                  child: Text(tr('Paga el premio desde la app'),
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              answered
                  ? (_voucherAnswer == 'yes'
                      ? '¡Apuntado! Te avisaremos cuando esté disponible.'
                      : 'Gracias, nos ayuda a decidir qué hacer.')
                  : trf('Estamos pensando en que el perdedor pueda comprar "{0}" como bono de un restaurante y regalárselo al ganador aquí mismo. ¿Lo usarías?', [d.prize]),
              style: TextStyle(color: AppColors.peachInk),
            ),
            if (!answered) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => answer('no'),
                      child: Text(tr('No')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => answer('yes'),
                      child: Text(tr('Sí, lo usaría')),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  late final Future<DuelResults> _future = _load();
  late String _view = widget.duel.winBy;

  FoodList get d => widget.duel;

  Future<DuelResults> _load() async {
    final restaurants = await Db.getListRestaurants(d.id);
    final ratings = await Db.getListRatings(d.id);
    return computeDuelResults(
      members: d.memberIds,
      categoryIds: d.categories.map((c) => c.id).toList(),
      restaurants: restaurants
          .map((r) => ScoredRestaurant(r.id, r.proposedBy ?? '', r.ratedBy))
          .toList(),
      ratings: ratings
          .map((x) => ScoredRating(x.restaurantId, x.uid, x.scores))
          .toList(),
    );
  }

  List<String> _names(List<String> uids) => uids.map(d.alias).toList();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Resultados')),
        actions: [
          FutureBuilder<DuelResults>(
            future: _future,
            builder: (context, snap) => IconButton(
              tooltip: tr('Compartir como historia'),
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: !snap.hasData
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ResultsStoryScreen(duel: d, results: snap.data!),
                        ),
                      ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: FutureBuilder<DuelResults>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text(trf('No se pudieron cargar: {0}', [snap.error])));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final res = snap.data!;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
                children: [
                  _winnerCard(res),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: FilledButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ResultsStoryScreen(duel: d, results: res),
                        ),
                      ),
                      icon: const Icon(Icons.ios_share_rounded),
                      label: Text(tr('Compartir en tu historia')),
                    ),
                  ),
                  if (d.prize.isNotEmpty && res.winners(d.winBy).isNotEmpty) _voucherCard(),
                  SectionTitle(tr('Clasificación')),
                  _ranking(res),
                  SectionTitle(tr('Premios de broma')),
                  _awards(res),
                  SectionTitle(tr('Por apartados')),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'others', label: Text(tr('Nota de los demás'))),
                      ButtonSegment(value: 'all', label: Text(tr('Con la propia'))),
                    ],
                    selected: {_view},
                    onSelectionChanged: (s) => setState(() => _view = s.first),
                  ),
                  const SizedBox(height: 8),
                  _table(res),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _winnerCard(DuelResults res) {
    final scheme = Theme.of(context).colorScheme;
    final winners = res.winners(d.winBy);
    final String title;
    if (winners.isEmpty) {
      title = 'No hay notas suficientes para decidir';
    } else if (winners.length == 1) {
      title = '¡Gana ${d.alias(winners.first)}!';
    } else {
      title = 'Empate entre ${joinNames(_names(winners))}';
    }
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Text('🏆', style: TextStyle(fontSize: 56)),
            if (winners.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final w in winners)
                    UserAvatar(uid: w, name: d.alias(w), radius: 30),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    color: scheme.onPrimaryContainer)),
            if (winners.isNotEmpty)
              Text(
                'con ${fmtScore(res.scores[winners.first]?.total(d.winBy))} ⭐ '
                '(${d.winBy == 'all' ? 'nota total' : 'nota de los demás'})',
                style: TextStyle(color: scheme.onPrimaryContainer),
              ),
            if (d.prize.isNotEmpty && winners.isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  winners.length == 1
                      ? trf('🎁 Se lleva: {0}', [d.prize])
                      : trf('🎁 Premio en juego: {0} (¿desempate?)', [d.prize]),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _ranking(DuelResults res) {
    const medals = ['🥇', '🥈', '🥉'];
    final order = res.ranking(d.winBy);
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < order.length; i++)
            Builder(builder: (context) {
              final uid = order[i];
              final s = res.scores[uid];
              return ListTile(
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(i < 3 ? medals[i] : '${i + 1}º',
                          style: const TextStyle(fontSize: 20)),
                    ),
                    UserAvatar(uid: uid, name: d.alias(uid)),
                  ],
                ),
                title: Text(d.alias(uid),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  trf('{0} restaurantes · Demás {1} · Total {2}', [s?.restaurants ?? 0, fmtScore(s?.totalOthers), fmtScore(s?.totalAll)]),
                ),
                trailing: ScoreBadge(s?.total(d.winBy), big: true),
              );
            }),
        ],
      ),
    );
  }

  Widget _awards(DuelResults res) {
    final tiles = <Widget>[];
    for (final c in d.categories) {
      final winners = res.categoryWinners(c.id, d.winBy);
      if (winners.isEmpty) continue;
      final a = awardFor(c);
      tiles.add(_awardTile(a,
          trf('{0} · {1} en {2}', [joinNames(_names(winners)), fmtScore(res.scores[winners.first]?.category(c.id, d.winBy)), c.label])));
    }
    final generous = res.mostGenerous();
    final harsh = res.harshest();
    if (d.memberIds.length > 1 && generous.isNotEmpty) {
      tiles.add(_awardTile(generousAward,
          trf('{0} · puso de media {1}', [joinNames(_names(generous)), fmtScore(res.scores[generous.first]?.givenAverage)])));
    }
    if (d.memberIds.length > 1 && harsh.isNotEmpty) {
      tiles.add(_awardTile(harshAward,
          trf('{0} · puso de media {1}', [joinNames(_names(harsh)), fmtScore(res.scores[harsh.first]?.givenAverage)])));
    }
    if (tiles.isEmpty) {
      return Card(
        child: ListTile(title: Text(tr('Sin notas suficientes para repartir premios.'))),
      );
    }
    return Card(child: Column(children: tiles));
  }

  Widget _awardTile(Award a, String text) => ListTile(
        leading: Text(a.emoji, style: const TextStyle(fontSize: 30)),
        title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(trf('{0}\n{1}', [a.reason, text])),
        isThreeLine: true,
      );

  Widget _table(DuelResults res) {
    final scheme = Theme.of(context).colorScheme;
    final members = d.memberIds;

    DataCell cell(double? v, List<String> best, String uid) => DataCell(Text(
          fmtScore(v),
          style: TextStyle(
            fontWeight: best.contains(uid) ? FontWeight.w900 : FontWeight.normal,
            color: best.contains(uid) ? scheme.primary : null,
          ),
        ));

    return Card(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 18,
          columns: [
            DataColumn(label: Text(tr('Apartado'))),
            for (final uid in members)
              DataColumn(label: Text(d.alias(uid)), numeric: true),
          ],
          rows: [
            for (final c in d.categories)
              DataRow(cells: [
                DataCell(Text(c.label)),
                for (final uid in members)
                  cell(res.scores[uid]?.category(c.id, _view),
                      res.categoryWinners(c.id, _view), uid),
              ]),
            DataRow(
              color: WidgetStatePropertyAll(scheme.primaryContainer.withValues(alpha: 0.4)),
              cells: [
                DataCell(Text(tr('TOTAL'), style: TextStyle(fontWeight: FontWeight.w900))),
                for (final uid in members)
                  cell(res.scores[uid]?.total(_view), res.winners(_view), uid),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

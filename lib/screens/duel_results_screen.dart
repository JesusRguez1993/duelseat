import 'package:flutter/material.dart';

import '../logic/awards.dart';
import '../logic/duel_scoring.dart';
import '../logic/duel_insights.dart';
import '../models/food_list.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../services/metrics.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'duel_create_screen.dart';
import 'duel_screen.dart';
import 'results_story_screen.dart';
import '../l10n/i18n.dart';

/// Resultados de un duelo terminado: quién gana y por qué, el mejor sitio, los piques
/// (quién te puntuó mejor y peor) y, plegadas, todas las notas y el detalle por apartados.
/// Las notas se desvelan al terminar: es un juego entre amigos.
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
  List<Restaurant> _places = const [];
  List<Rating> _ratings = const [];
  DuelInsights? _insights;
  bool _rematching = false;

  FoodList get d => widget.duel;
  List<String> get _players => d.activeIds;

  Future<DuelResults> _load() async {
    final restaurants = await Db.getListRestaurants(d.id);
    final ratings = await Db.getListRatings(d.id);
    final scored = restaurants.map((r) => ScoredRestaurant(r.id, r.proposedBy ?? '', r.ratedBy)).toList();
    final sr = ratings.map((x) => ScoredRating(x.restaurantId, x.uid, x.scores)).toList();
    _places = restaurants;
    _ratings = ratings;
    _insights = DuelInsights(restaurants: scored, ratings: sr, players: _players);
    return computeDuelResults(
      members: _players,
      categoryIds: d.categories.map((c) => c.id).toList(),
      restaurants: scored,
      ratings: sr,
    );
  }

  String _placeName(String id) => _places.where((r) => r.id == id).firstOrNull?.name ?? '?';
  String _who(String uid) => uid == Db.uid ? tr('Tú') : d.alias(uid);

  Future<void> _rematch() async {
    final how = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🔥', style: TextStyle(fontSize: 40)),
            Text(tr('¡Revancha!'), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
            const SizedBox(height: 8),
            ListTile(
              leading: const Text('⚡', style: TextStyle(fontSize: 26)),
              title: Text(tr('Mismas reglas, ¡ya!'), style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(tr('Mismo grupo, mismos apartados y mismo premio. Un toque y listo.')),
              onTap: () => Navigator.pop(ctx, 'same'),
            ),
            ListTile(
              leading: const Text('🛠️', style: TextStyle(fontSize: 26)),
              title: Text(tr('Cambiar las reglas'), style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(tr('Empieza con todo igual y cambia lo que quieras: apartados, duración, premio, rivales…')),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (how == null || !mounted) return;
    if (how == 'edit') {
      Metrics.log(Ev.duelAction, {'a': 'rematch_edit'});
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => DuelCreateScreen(rematchOf: d)));
      return;
    }
    setState(() => _rematching = true);
    try {
      final id = await Db.createRematch(d);
      Metrics.log(Ev.duelAction, {'a': 'rematch'});
      if (!mounted) return;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => DuelScreen(listId: id)));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo crear la revancha: {0}', [e]));
    } finally {
      if (mounted) setState(() => _rematching = false);
    }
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
              onPressed: !snap.hasData ? null : () => _openStory(snap.data!),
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
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            backgroundColor: AppColors.peach,
                            foregroundColor: AppColors.aubergine,
                          ),
                          onPressed: _rematching ? null : _rematch,
                          icon: const Text('🔁', style: TextStyle(fontSize: 18)),
                          label: Text(tr('¡Revancha!'), style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                          onPressed: () => _openStory(res),
                          icon: const Icon(Icons.ios_share_rounded),
                          label: Text(tr('A tu historia')),
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    child: Text(tr('Revancha: mismo grupo y mismas reglas; les llega el reto al momento.'),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ),
                  if (d.prize.isNotEmpty && res.winners(d.winBy).isNotEmpty) _voucherCard(),
                  ..._highlights(),
                  SectionTitle(tr('Clasificación')),
                  _ranking(res),
                  ..._piques(),
                  SectionTitle(tr('Premios de broma')),
                  _awards(res),
                  const SizedBox(height: 8),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      leading: const Text('👀', style: TextStyle(fontSize: 22)),
                      title: Text(tr('Todas las notas, al descubierto'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(tr('Cada sitio con la nota que le puso cada uno')),
                      children: [_allNotes()],
                    ),
                  ),
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: ExpansionTile(
                      leading: const Text('📊', style: TextStyle(fontSize: 22)),
                      title: Text(tr('Detalle por apartados'), style: const TextStyle(fontWeight: FontWeight.w800)),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: SegmentedButton<String>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(value: 'others', label: Text(tr('Nota de los demás'))),
                              ButtonSegment(value: 'all', label: Text(tr('Con la propia'))),
                            ],
                            selected: {_view},
                            onSelectionChanged: (s) => setState(() => _view = s.first),
                          ),
                        ),
                        const SizedBox(height: 8),
                        _table(res),
                      ],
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

  void _openStory(DuelResults res) {
    final best = _insights?.best();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResultsStoryScreen(
          duel: d,
          results: res,
          bestPlace: best == null ? null : _placeName(best.restaurantId),
          bestScore: best?.average,
          insights: _insights,
          places: {for (final r in _places) r.id: (r.name, r.proposedBy ?? '')},
        ),
      ),
    );
  }

  /// Una frase que explica el resultado a la primera.
  String _headline(DuelResults res) {
    final w = res.winners(d.winBy);
    if (w.isEmpty) return tr('No hubo notas suficientes para decidir un ganador.');
    final score = fmtScore(res.scores[w.first]?.total(d.winBy));
    final how = d.winBy == 'all' ? tr('de media') : tr('de media según los demás');
    if (w.length > 1) return trf('Empate a {0} {1}. ¿Desempate en la revancha?', [score, how]);
    final order = res.ranking(d.winBy);
    final second = order.length > 1 ? res.scores[order[1]]?.total(d.winBy) : null;
    final top = res.scores[w.first]?.total(d.winBy);
    final margin = second != null && top != null ? top - second : null;
    final who = w.first == Db.uid ? tr('Ganas tú') : trf('Gana {0}', [d.alias(w.first)]);
    final extra = margin == null
        ? ''
        : margin < 0.15
            ? tr(' ¡Por los pelos!')
            : (margin >= 1 ? tr(' Paliza.') : '');
    return trf('{0}: sus sitios sacaron un {1} {2}.{3}', [who, score, how, extra]);
  }

  Widget _winnerCard(DuelResults res) {
    final winners = res.winners(d.winBy);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.aubergine, Color(0xFF7A3B6E), Color(0xFFE88A6A)],
        ),
      ),
      child: Column(
        children: [
          const Text('🏆', style: TextStyle(fontSize: 54)),
          if (winners.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final w in winners)
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(color: AppColors.peach, shape: BoxShape.circle),
                    child: UserAvatar(uid: w, name: d.alias(w), radius: 34),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(
            winners.isEmpty
                ? tr('Sin ganador')
                : winners.length == 1
                    ? (winners.first == Db.uid ? tr('¡Has ganado!') : trf('¡Gana {0}!', [d.alias(winners.first)]))
                    : trf('Empate: {0}', [joinNames(_names(winners))]),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white),
          ),
          const SizedBox(height: 6),
          Text(_headline(res),
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 15)),
          if (d.closedBy == 'owner') ...[
            const SizedBox(height: 6),
            Text(trf('{0} terminó el duelo con lo que había.', [d.alias(d.ownerId)]),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12)),
          ],
          if (d.prize.isNotEmpty && winners.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
              child: Text(
                winners.length == 1 ? trf('🎁 Se lleva: {0}', [d.prize]) : trf('🎁 Premio en juego: {0}', [d.prize]),
                style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// El mejor sitio del duelo y el que nadie repetiría.
  List<Widget> _highlights() {
    final ins = _insights;
    if (ins == null) return const [];
    final best = ins.best();
    final worst = ins.worst();
    if (best == null) return const [];
    Widget tile(String emoji, String title, PlaceScore p, Color bg) {
      final r = _places.where((x) => x.id == p.restaurantId).firstOrNull;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$emoji $title', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(r?.name ?? '?', maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 2),
              Text(trf('{0} ⭐ · propuesto por {1}', [fmtScore(p.average), _who(r?.proposedBy ?? '')]),
                  style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ),
      );
    }

    return [
      SectionTitle(tr('Lo mejor y lo peor')),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          tile('🍽️', tr('El mejor sitio'), best, AppColors.mintSoft),
          if (worst != null) ...[const SizedBox(width: 10), tile('🙈', tr('El que nadie repetiría'), worst, AppColors.peachSoft)],
        ],
      ),
    ];
  }

  /// Piques: quién te puntuó mejor y peor, el más creído y la mayor discusión.
  List<Widget> _piques() {
    final ins = _insights;
    if (ins == null || _players.length < 2) return const [];
    final tiles = <Widget>[];
    final me = Db.uid;
    if (_players.contains(me)) {
      final raters = ins.ratersOf(me);
      if (raters.isNotEmpty) {
        tiles.add(_pique('💖', tr('Tu mayor fan'),
            trf('{0} puso a tus sitios un {1} de media.', [d.alias(raters.first.uid), fmtScore(raters.first.average)])));
        if (raters.length > 1 || raters.first.average < 3) {
          final low = raters.last;
          tiles.add(_pique('🔪', tr('Quien peor te puntuó'),
              trf('{0}: un {1} a tus sitios. Esto no se olvida.', [d.alias(low.uid), fmtScore(low.average)])));
        }
      }
    }
    final self = ins.mostSelfConfident();
    if (self != null) {
      tiles.add(_pique('🦚', tr('El más creído'),
          trf('{0} se puntuó {1} puntos más que los demás a sus propios sitios.', [_who(self.uid), fmtScore(self.average)])));
    }
    final dis = ins.biggestDisagreement();
    if (dis != null) {
      tiles.add(_pique('🥊', tr('La gran discusión'),
          trf('{0}: {1} le dio un {2} y {3} un {4}.',
              [_placeName(dis.restaurantId), _who(dis.highUid), fmtScore(dis.high), _who(dis.lowUid), fmtScore(dis.low)])));
    }
    if (tiles.isEmpty) return const [];
    return [SectionTitle(tr('Piques')), Card(child: Column(children: tiles))];
  }

  Widget _pique(String emoji, String title, String text) => ListTile(
        leading: Text(emoji, style: const TextStyle(fontSize: 28)),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(text),
      );

  /// Todos los sitios con la nota de cada persona, de mejor a peor según los demás.
  Widget _allNotes() {
    double score(Restaurant r) {
      final o = _ratings.where((x) => x.restaurantId == r.id && x.uid != r.proposedBy).map((x) => x.average).whereType<double>().toList();
      return o.isEmpty ? -1 : o.reduce((a, b) => a + b) / o.length;
    }

    final sorted = [..._places]..sort((a, b) => score(b).compareTo(score(a)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(children: [for (final r in sorted) _placeVotes(r)]),
    );
  }

  /// Explica en una línea cómo se decide quién gana.
  String get _ruleText => d.winBy == 'all'
      ? tr('Cuenta la media de todas las notas, también la que cada uno pone a sus propios sitios.')
      : tr('Cuenta solo lo que opinan los demás: la nota que pones a tus propios sitios no suma.');

  Widget _ranking(DuelResults res) {
    const medals = ['🥇', '🥈', '🥉'];
    final order = res.ranking(d.winBy);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                const Text('⚖️', style: TextStyle(fontSize: 18)),
                const SizedBox(width: 8),
                Expanded(child: Text(_ruleText, style: TextStyle(fontSize: 13, color: AppColors.muted))),
              ],
            ),
          ),
          for (var i = 0; i < order.length; i++)
            Builder(builder: (context) {
              final uid = order[i];
              final s = res.scores[uid];
              final mine = _places.where((r) => r.proposedBy == uid).toList();
              return ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 30,
                      child: Text(i < 3 ? medals[i] : '${i + 1}º', style: const TextStyle(fontSize: 20)),
                    ),
                    UserAvatar(uid: uid, name: d.alias(uid)),
                  ],
                ),
                title: Text(_who(uid), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(
                  trf('Según los demás {0} · con su voto {1}', [fmtScore(s?.totalOthers), fmtScore(s?.totalAll)]),
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: ScoreBadge(s?.total(d.winBy), big: true),
                childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                children: [
                  if (mine.isEmpty) Text(tr('No propuso sitios.')),
                  for (final r in mine) _placeVotes(r),
                ],
              );
            }),
          for (final uid in d.retiredIds)
            Opacity(
              opacity: 0.5,
              child: ListTile(
                leading: UserAvatar(uid: uid, name: d.alias(uid)),
                title: Text(d.alias(uid)),
                subtitle: Text(tr('Se retiró: fuera de la clasificación')),
              ),
            ),
        ],
      ),
    );
  }

  /// Un sitio con la nota que le puso cada persona (la de quien lo propuso, marcada).
  Widget _placeVotes(Restaurant r) {
    final votes = _ratings.where((x) => x.restaurantId == r.id).toList();
    final others = votes.where((x) => x.uid != r.proposedBy).map((x) => x.average).whereType<double>().toList();
    final avg = others.isEmpty ? null : others.reduce((a, b) => a + b) / others.length;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.lavender,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(trf('Lo propuso {0}', [_who(r.proposedBy ?? '')]),
                        style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ScoreBadge(avg),
                  Text(tr('los demás'), style: TextStyle(fontSize: 11, color: AppColors.muted)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final u in d.memberIds)
                Builder(builder: (context) {
                  final v = votes.where((x) => x.uid == u).firstOrNull;
                  final own = u == r.proposedBy;
                  return Container(
                    padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
                    decoration: BoxDecoration(
                      color: own ? Colors.transparent : AppColors.surface,
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: own ? AppColors.muted : AppColors.border, style: BorderStyle.solid),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        UserAvatar(uid: u, name: d.alias(u), radius: 11),
                        const SizedBox(width: 6),
                        Text(
                          v == null ? '—' : fmtScore(v.average),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontStyle: own ? FontStyle.italic : FontStyle.normal,
                            color: own ? AppColors.muted : AppColors.ink,
                          ),
                        ),
                        if (own) Text(' ${tr('(suya)')}', style: TextStyle(fontSize: 11, color: AppColors.muted)),
                      ],
                    ),
                  );
                }),
            ],
          ),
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
    if (_players.length > 1 && generous.isNotEmpty) {
      tiles.add(_awardTile(generousAward,
          trf('{0} · puso de media {1}', [joinNames(_names(generous)), fmtScore(res.scores[generous.first]?.givenAverage)])));
    }
    if (_players.length > 1 && harsh.isNotEmpty) {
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
    final members = _players;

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

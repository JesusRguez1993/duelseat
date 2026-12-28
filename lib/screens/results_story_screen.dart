import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/awards.dart';
import '../logic/duel_insights.dart';
import '../logic/duel_scoring.dart';
import '../models/food_list.dart';
import '../theme.dart';
import '../utils/download.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// Imagen de los resultados en formato historia (1080 × 1920) para compartir.
class ResultsStoryScreen extends StatefulWidget {
  final FoodList duel;
  final DuelResults results;
  final String? bestPlace;
  final double? bestScore;
  final DuelInsights? insights;

  /// id del sitio → (nombre, quién lo propuso).
  final Map<String, (String, String)> places;
  const ResultsStoryScreen({
    super.key,
    required this.duel,
    required this.results,
    this.bestPlace,
    this.bestScore,
    this.insights,
    this.places = const {},
  });

  @override
  State<ResultsStoryScreen> createState() => _ResultsStoryScreenState();
}

class _ResultsStoryScreenState extends State<ResultsStoryScreen> {
  final _key = GlobalKey();
  bool _busy = false;

  static const _w = 360.0, _h = 640.0;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1080 / _w);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      const name = 'duelseat-resultados.png';
      try {
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/png', name: name)],
          text: trf('¿Quién elige mejor dónde comer? Resultados de "{0}" en DuelsEat', [widget.duel.name]),
        ));
      } catch (_) {
        final ok = await downloadBytes(bytes, name, 'image/png');
        if (mounted) {
          showSnack(context, ok
              ? tr('Imagen descargada: súbela a tu historia desde la galería.')
              : tr('No se pudo compartir la imagen.'));
        }
      }
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo crear la imagen: {0}', [e]));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Compartir resultados'))),
      body: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Center(
                child: FittedBox(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(color: Color(0x332A1533), blurRadius: 24, offset: Offset(0, 10)),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: RepaintBoundary(
                        key: _key,
                        child: SizedBox(width: _w, height: _h, child: _StoryCard(widget)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _share,
                  icon: _busy
                      ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.ios_share_rounded),
                  label: Text(tr('Compartir imagen')),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StoryCard extends StatelessWidget {
  final ResultsStoryScreen w;
  const _StoryCard(this.w);

  FoodList get d => w.duel;
  DuelResults get res => w.results;

  @override
  Widget build(BuildContext context) {
    final winners = res.winners(d.winBy);
    final ranking = res.ranking(d.winBy).where((u) => res.scores[u]?.total(d.winBy) != null).toList();
    final ins = w.insights;
    String name(String id) => w.places[id]?.$1 ?? '?';
    String by(String id) => d.alias(w.places[id]?.$2 ?? '');
    final best = ins?.best();
    final worst = ins?.worst();

    // Piques divertidos (como mucho 2), y si no hay, premios por apartado.
    final fun = <(String, String, String)>[];
    final self = ins?.mostSelfConfident();
    if (self != null) {
      fun.add(('🦚', tr('El más creído'), trf('{0} se puso {1} puntos más que los demás', [d.alias(self.uid), fmtScore(self.average)])));
    }
    final dis = ins?.biggestDisagreement();
    if (dis != null) {
      fun.add(('🥊', tr('La gran discusión'),
          trf('{0}: {1} le dio un {2} y {3} un {4}', [name(dis.restaurantId), d.alias(dis.highUid), fmtScore(dis.high), d.alias(dis.lowUid), fmtScore(dis.low)])));
    }
    final generous = res.mostGenerous();
    if (fun.length < 2 && generous.length == 1) {
      fun.add(('💖', tr('Corazón generoso'), trf('{0}, el que mejores notas repartió', [d.alias(generous.first)])));
    }
    for (final c in d.categories) {
      if (fun.length >= 2) break;
      final cw = res.categoryWinners(c.id, d.winBy);
      if (cw.isEmpty) continue;
      final a = awardFor(c);
      fun.add((a.emoji, a.title, cw.map(d.alias).join(tr(' y '))));
    }

    final title = winners.isEmpty
        ? tr('Sin ganador')
        : winners.length == 1
            ? trf('¡Gana {0}!', [d.alias(winners.first)])
            : tr('¡Empate!');

    TextStyle t(double size, {Color color = Colors.white, FontWeight wt = FontWeight.w600, double h = 1.15}) =>
        TextStyle(fontSize: size, color: color, fontWeight: wt, height: h, decoration: TextDecoration.none);

    String initial(String u) {
      final a = d.alias(u).trim();
      return a.isEmpty ? '?' : a[0].toUpperCase();
    }

    // Podio: 2.º, 1.º, 3.º.
    Widget step(String? u, int place, double height) {
      if (u == null) return const Expanded(child: SizedBox());
      final colors = [AppColors.peach, const Color(0xFFDCD3E3), const Color(0xFFE8B38A)];
      final medal = ['🥇', '🥈', '🥉'][place - 1];
      return Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(medal, style: const TextStyle(fontSize: 20)),
            const SizedBox(height: 2),
            Container(
              width: place == 1 ? 46 : 38,
              height: place == 1 ? 46 : 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: colors[place - 1], shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2)),
              child: Text(initial(u), style: t(place == 1 ? 20 : 16, color: AppColors.aubergine, wt: FontWeight.w900)),
            ),
            const SizedBox(height: 4),
            Text(d.alias(u), maxLines: 1, overflow: TextOverflow.ellipsis, style: t(13, wt: FontWeight.w800)),
            const SizedBox(height: 4),
            Container(
              height: height,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              alignment: Alignment.topCenter,
              padding: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(
                color: place == 1 ? AppColors.peach : const Color(0x33FFFFFF),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
              ),
              child: Text('${fmtScore(res.scores[u]?.total(d.winBy))} ⭐',
                  style: t(15, color: place == 1 ? AppColors.aubergine : Colors.white, wt: FontWeight.w900)),
            ),
          ],
        ),
      );
    }

    Widget box(String emoji, String head, String body, Color bg) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 7),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(head, style: t(12, color: AppColors.peach, wt: FontWeight.w800)),
                    Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: t(13, h: 1.2)),
                  ],
                ),
              ),
            ],
          ),
        );

    final at = (int i) => i < ranking.length ? ranking[i] : null;

    return Material(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.aubergine, Color(0xFF5B2A6E), Color(0xFFB8576A)],
          ),
        ),
        child: Stack(
          children: [
            // Confeti.
            for (final (x, y, e) in const [
              (14.0, 70.0, '🎉'), (300.0, 40.0, '✨'), (320.0, 150.0, '🎊'), (24.0, 200.0, '⭐'), (290.0, 250.0, '🍷'),
            ])
              Positioned(left: x, top: y, child: Text(e, style: const TextStyle(fontSize: 22))),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset('assets/brand/logo.png', width: 26, height: 26),
                      ),
                      const SizedBox(width: 8),
                      Text.rich(TextSpan(children: [
                        TextSpan(text: tr('Duels'), style: t(16, wt: FontWeight.w800)),
                        TextSpan(text: tr('Eat'), style: t(16, color: AppColors.peach, wt: FontWeight.w800)),
                      ])),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0x33FFFFFF), borderRadius: BorderRadius.circular(20)),
                        child: Text(tr('RESULTADOS'), style: t(11, wt: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Text(d.name.toUpperCase(),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: t(13, color: AppColors.mint, wt: FontWeight.w800)),
                  ),
                  const SizedBox(height: 4),
                  Center(
                    child: Text(title,
                        maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                        style: t(36, color: AppColors.peach, wt: FontWeight.w900, h: 1.05)),
                  ),
                  if (d.prize.isNotEmpty && winners.length == 1)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(trf('🎁 Se lleva: {0}', [d.prize]),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: t(14, wt: FontWeight.w700)),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 176,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [step(at(1), 2, 44), step(at(0), 1, 62), step(at(2), 3, 30)],
                    ),
                  ),
                  if (ranking.length > 3)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        [for (var i = 3; i < ranking.length && i < 6; i++) '${i + 1}. ${d.alias(ranking[i])} ${fmtScore(res.scores[ranking[i]]?.total(d.winBy))}'].join('   '),
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: t(12, color: const Color(0xCCFFFFFF)),
                      ),
                    ),
                  const SizedBox(height: 10),
                  // Lo de abajo nunca desborda: si no cabe, se recorta (sin franjas amarillas).
                  Expanded(
                    child: SingleChildScrollView(
                      physics: const NeverScrollableScrollPhysics(),
                      child: Column(
                        children: [
                  if (best != null)
                    box('🍽️', tr('El mejor sitio'), '${name(best.restaurantId)} · ${fmtScore(best.average)} ⭐ (${by(best.restaurantId)})', const Color(0x336FD6B8))
                  else if (w.bestPlace != null)
                    box('🍽️', tr('El mejor sitio'), '${w.bestPlace}${w.bestScore != null ? ' · ${fmtScore(w.bestScore)} ⭐' : ''}', const Color(0x336FD6B8)),
                  if (worst != null)
                    box('🙈', tr('El que nadie repetiría'), '${name(worst.restaurantId)} · ${fmtScore(worst.average)} ⭐ (${by(worst.restaurantId)})', const Color(0x1FFFFFFF)),
                  for (final (e, h, b) in fun.take(worst == null ? 3 : 2)) box(e, h, b, const Color(0x1FFFFFFF)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(tr('¿Quién elige mejor dónde comer? Retad a los vuestros en DuelsEat'),
                        textAlign: TextAlign.center,
                        style: t(11.5, color: const Color(0xB3FFFFFF), wt: FontWeight.w500, h: 1.3)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

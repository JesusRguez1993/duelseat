import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/awards.dart';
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
  const ResultsStoryScreen({super.key, required this.duel, required this.results, this.bestPlace, this.bestScore});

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
                        child: SizedBox(width: _w, height: _h, child: _StoryCard(widget.duel, widget.results, widget.bestPlace, widget.bestScore)),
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
  final FoodList d;
  final DuelResults res;
  final String? bestPlace;
  final double? bestScore;
  const _StoryCard(this.d, this.res, this.bestPlace, this.bestScore);

  @override
  Widget build(BuildContext context) {
    final winners = res.winners(d.winBy);
    final ranking = res.ranking(d.winBy).take(5).toList();
    final awards = <(Award, String)>[];
    for (final c in d.categories) {
      final w = res.categoryWinners(c.id, d.winBy);
      if (w.isEmpty) continue;
      awards.add((awardFor(c), w.map(d.alias).join(tr(' y '))));
      if (awards.length == 2) break;
    }
    final title = winners.isEmpty
        ? 'Sin ganador'
        : winners.length == 1
            ? d.alias(winners.first)
            : 'Empate';
    final top = winners.isEmpty ? null : res.scores[winners.first]?.total(d.winBy);

    TextStyle t(double size, {Color color = Colors.white, FontWeight w = FontWeight.w600, double h = 1.15}) =>
        TextStyle(fontSize: size, color: color, fontWeight: w, height: h, decoration: TextDecoration.none);

    return Material(
      color: AppColors.aubergine,
      child: Stack(
        children: [
          Positioned(
            right: -60,
            top: -60,
            child: Container(
              width: 220,
              height: 220,
              decoration: const BoxDecoration(color: Color(0x22FFB08A), shape: BoxShape.circle),
            ),
          ),
          Positioned(
            left: -40,
            bottom: 80,
            child: Container(
              width: 160,
              height: 160,
              decoration: const BoxDecoration(color: Color(0x1A6FD6B8), shape: BoxShape.circle),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 34, 26, 26),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset('assets/brand/logo.png', width: 30, height: 30),
                    ),
                    const SizedBox(width: 8),
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(text: tr('Duels'), style: t(18, w: FontWeight.w800)),
                        TextSpan(text: tr('Eat'), style: t(18, color: AppColors.peach, w: FontWeight.w800)),
                      ]),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                Text(d.name.toUpperCase(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t(14, color: AppColors.mint, w: FontWeight.w800, h: 1.2)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded, color: AppColors.peach, size: 30),
                    const SizedBox(width: 6),
                    Text(winners.length == 1 ? tr('Gana') : tr('Resultado'), style: t(20, color: const Color(0xCCFFFFFF))),
                  ],
                ),
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t(46, color: AppColors.peach, w: FontWeight.w800, h: 1.05)),
                if (top != null)
                  Text(trf('{0} de 5 estrellas', [fmtScore(top)]), style: t(16, color: const Color(0xCCFFFFFF))),
                const SizedBox(height: 22),
                for (var i = 0; i < ranking.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        SizedBox(width: 26, child: Text('${i + 1}', style: t(16, color: AppColors.mint, w: FontWeight.w800))),
                        Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i == 0 ? AppColors.peach : const Color(0x33FFFFFF),
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            d.alias(ranking[i]).trim().isEmpty ? '?' : d.alias(ranking[i]).trim()[0].toUpperCase(),
                            style: t(14, color: i == 0 ? AppColors.aubergine : Colors.white, w: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(d.alias(ranking[i]),
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: t(17)),
                        ),
                        Text(fmtScore(res.scores[ranking[i]]?.total(d.winBy)),
                            style: t(17, w: FontWeight.w800)),
                      ],
                    ),
                  ),
                const Spacer(),
                if (bestPlace != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: const Color(0x336FD6B8), borderRadius: BorderRadius.circular(14)),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: tr('🍽️ El mejor sitio: '), style: t(14, color: AppColors.mint, w: FontWeight.w800)),
                        TextSpan(text: '$bestPlace${bestScore != null ? ' · ${fmtScore(bestScore)}' : ''}', style: t(14)),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                for (final (a, who) in awards.take(bestPlace != null ? 1 : 2))
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0x1FFFFFFF),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '${a.title}: ', style: t(14, color: AppColors.peach, w: FontWeight.w800)),
                        TextSpan(text: who, style: t(14)),
                      ]),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (d.prize.isNotEmpty && winners.length == 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(trf('Se lleva: {0}', [d.prize]),
                        maxLines: 2, overflow: TextOverflow.ellipsis, style: t(15, color: AppColors.mint, w: FontWeight.w700)),
                  ),
                const SizedBox(height: 14),
                Text(tr('¿Quién elige mejor dónde comer? Retad a los vuestros en DuelsEat'),
                    style: t(12, color: const Color(0x99FFFFFF), w: FontWeight.w500, h: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

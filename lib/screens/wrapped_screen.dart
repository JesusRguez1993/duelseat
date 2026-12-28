import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../logic/stats.dart';
import '../models/food_list.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/download.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// "Tu año en DuelsEat", al estilo del Wrapped de Spotify. Solo se puede abrir en su
/// ventana: del 1 de diciembre al 15 de enero (el del año que acaba).
class Wrapped {
  /// Año del resumen si hoy está abierto, o null.
  static int? openYear([DateTime? now]) {
    final n = now ?? DateTime.now();
    if (n.month == 12) return n.year;
    if (n.month == 1 && n.day <= 15) return n.year - 1;
    return null;
  }

  static String until(int year) => trf('Disponible hasta el 15 de enero de {0}', [year + 1]);
}

/// Tarjeta para el perfil (solo sale cuando está abierto).
class WrappedCard extends StatelessWidget {
  const WrappedCard({super.key});

  @override
  Widget build(BuildContext context) {
    final year = Wrapped.openYear();
    if (year == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => WrappedScreen(year: year))),
          child: Ink(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1DB98A), Color(0xFF5B2A6E), Color(0xFFFF7A59)],
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                const Text('🎁', style: TextStyle(fontSize: 36)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(trf('Tu {0} en DuelsEat', [year]),
                          style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                      Text(Wrapped.until(year),
                          style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5)),
                    ],
                  ),
                ),
                const Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 34),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class YearData {
  final int year;
  final int visits;
  final int places;
  final int newPlaces;
  final String? topCuisine;
  final int topCuisineCount;
  final Restaurant? best;
  final Restaurant? mostRepeated;
  final int mostRepeatedCount;
  final int? busiestMonth;
  final int busiestMonthCount;
  final double? avg;
  final int duels;
  final int lists;
  final String profileEmoji;
  final String profileTitle;

  const YearData({
    required this.year,
    required this.visits,
    required this.places,
    required this.newPlaces,
    required this.topCuisine,
    required this.topCuisineCount,
    required this.best,
    required this.mostRepeated,
    required this.mostRepeatedCount,
    required this.busiestMonth,
    required this.busiestMonthCount,
    required this.avg,
    required this.duels,
    required this.lists,
    required this.profileEmoji,
    required this.profileTitle,
  });

  static YearData fromData(int year, List<Restaurant> mine, List<FoodList> lists) {
    List<DateTime> datesOf(Restaurant r) =>
        r.visitDates.isNotEmpty ? r.visitDates : [if (r.visitedAt != null) r.visitedAt!];
    final inYear = <Restaurant, int>{};
    var newPlaces = 0;
    final months = <int, int>{};
    for (final r in mine) {
      final all = datesOf(r);
      final ys = all.where((d) => d.year == year).toList();
      if (ys.isEmpty) continue;
      inYear[r] = ys.length;
      if (!all.any((d) => d.year < year)) newPlaces++;
      for (final d in ys) {
        months[d.month] = (months[d.month] ?? 0) + 1;
      }
    }
    final visits = inYear.values.fold(0, (a, b) => a + b);
    final cuisines = <String, int>{};
    for (final r in inYear.keys) {
      final c = r.cuisine.trim();
      if (c.isNotEmpty) cuisines[c] = (cuisines[c] ?? 0) + 1;
    }
    final topC = cuisines.entries.isEmpty ? null : (cuisines.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first;
    final rated = inYear.keys.where((r) => r.average != null).toList()
      ..sort((a, b) => b.average!.compareTo(a.average!));
    final repeated = inYear.entries.where((e) => e.value > 1).toList()..sort((a, b) => b.value.compareTo(a.value));
    final busiest = months.entries.isEmpty ? null : (months.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).first;
    final avg = averageOf(inYear.keys.map((r) => r.average));
    final (emoji, title) = switch (avg) {
      null => ('🍽️', tr('Comensal en prácticas')),
      >= 4.3 => ('😇', tr('Corazón generoso')),
      >= 3.6 => ('😋', tr('Buen saque, buen criterio')),
      >= 3.0 => ('🧐', tr('Paladar exigente')),
      _ => ('🔪', tr('Crítico implacable')),
    };
    bool thisYear(FoodList l) => (l.createdAt ?? DateTime(1970)).year == year || (l.finishedAt?.year == year);
    return YearData(
      year: year,
      visits: visits,
      places: inYear.length,
      newPlaces: newPlaces,
      topCuisine: topC?.key,
      topCuisineCount: topC?.value ?? 0,
      best: rated.firstOrNull,
      mostRepeated: repeated.firstOrNull?.key,
      mostRepeatedCount: repeated.firstOrNull?.value ?? 0,
      busiestMonth: busiest?.key,
      busiestMonthCount: busiest?.value ?? 0,
      avg: avg,
      duels: lists.where((l) => l.isDuel && thisYear(l)).length,
      lists: lists.where((l) => !l.isDuel && thisYear(l)).length,
      profileEmoji: emoji,
      profileTitle: title,
    );
  }
}

const _monthNames = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio',
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];

class WrappedScreen extends StatefulWidget {
  final int year;
  const WrappedScreen({super.key, required this.year});

  @override
  State<WrappedScreen> createState() => _WrappedScreenState();
}

class _WrappedScreenState extends State<WrappedScreen> {
  late final Future<YearData> _data = _load();
  final _page = PageController();
  final _shareKey = GlobalKey();
  int _index = 0;
  bool _busy = false;

  Future<YearData> _load() async {
    // Para no mandar el aviso de "se acaba" a quien ya lo ha visto.
    Db.userRef(Db.uid).collection('private').doc('wrapped').set({'seenYear': widget.year}).catchError((_) {});
    final mine = await Db.myRestaurantsStream().first;
    List<FoodList> lists = const [];
    try {
      lists = await Db.myListsStream().first.timeout(const Duration(seconds: 6));
    } catch (_) {}
    return YearData.fromData(widget.year, mine, lists);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go(int delta, int count) {
    final next = (_index + delta).clamp(0, count - 1);
    _page.animateToPage(next, duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
  }

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary = _shareKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1080 / 360);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final bytes = data!.buffer.asUint8List();
      final name = 'duelseat-${widget.year}.png';
      try {
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/png', name: name)],
          text: trf('Mi {0} en DuelsEat 🍽️', [widget.year]),
        ));
      } catch (_) {
        final ok = await downloadBytes(bytes, name, 'image/png');
        if (mounted) {
          showSnack(context, ok ? tr('Imagen descargada: súbela a tu historia desde la galería.') : tr('No se pudo compartir la imagen.'));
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
      backgroundColor: AppColors.aubergine,
      body: SafeArea(
        child: FutureBuilder<YearData>(
          future: _data,
          builder: (context, snap) {
            if (snap.hasError) {
              return Center(child: Text(trf('Error: {0}', [snap.error]), style: const TextStyle(color: Colors.white)));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator(color: Colors.white));
            final d = snap.data!;
            final slides = _slides(d);
            return Stack(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) {
                    final w = MediaQuery.of(context).size.width;
                    _go(e.localPosition.dx < w / 3 ? -1 : 1, slides.length);
                  },
                  child: PageView(
                    controller: _page,
                    onPageChanged: (i) => setState(() => _index = i),
                    children: slides,
                  ),
                ),
                // Barras de progreso, como en las historias.
                Positioned(
                  left: 12,
                  right: 12,
                  top: 8,
                  child: Row(
                    children: [
                      for (var i = 0; i < slides.length; i++)
                        Expanded(
                          child: Container(
                            height: 3.5,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: i <= _index ? Colors.white : Colors.white.withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 16,
                  child: IconButton(
                    tooltip: tr('Cerrar'),
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  TextStyle _t(double size, {Color color = Colors.white, FontWeight w = FontWeight.w700, double h = 1.15}) =>
      TextStyle(fontSize: size, color: color, fontWeight: w, height: h, decoration: TextDecoration.none);

  Widget _slide(List<Color> colors, List<Widget> children) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
        ),
        padding: const EdgeInsets.fromLTRB(28, 60, 28, 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );

  List<Widget> _slides(YearData d) {
    final y = d.year;
    if (d.visits == 0) {
      return [
        _slide(const [AppColors.aubergine, Color(0xFF7A3B6E)], [
          const Text('🍽️', style: TextStyle(fontSize: 70)),
          const SizedBox(height: 16),
          Text(trf('Tu {0} en DuelsEat', [y]), style: _t(34, w: FontWeight.w900)),
          const SizedBox(height: 12),
          Text(tr('Este año aún no has apuntado visitas. Valora los sitios a los que vas y el año que viene tendrás tu resumen.'),
              style: _t(17, w: FontWeight.w500, h: 1.35)),
        ]),
      ];
    }
    final big = _t(64, w: FontWeight.w900, h: 1);
    final mid = _t(26, w: FontWeight.w900, h: 1.1);
    final body = _t(17, w: FontWeight.w500, h: 1.35, color: Colors.white.withValues(alpha: 0.92));
    return [
      _slide(const [AppColors.aubergine, Color(0xFF5B2A6E), Color(0xFFB8576A)], [
        const Text('🎁', style: TextStyle(fontSize: 70)),
        const SizedBox(height: 16),
        Text(trf('Tu {0}\nen DuelsEat', [y]), style: _t(40, w: FontWeight.w900, h: 1.05)),
        const SizedBox(height: 14),
        Text(tr('Lo que has comido, dónde y con qué nota. Toca para avanzar.'), style: body),
      ]),
      _slide(const [Color(0xFF146150), Color(0xFF1DB98A)], [
        Text(tr('Este año saliste a comer'), style: body),
        Text('${d.visits}', style: big),
        Text(d.visits == 1 ? tr('vez') : tr('veces'), style: mid),
        const SizedBox(height: 18),
        Text(trf('A {0} sitios distintos, y {1} eran nuevos para ti.', [d.places, d.newPlaces]), style: body),
        if (d.busiestMonth != null) ...[
          const SizedBox(height: 10),
          Text(trf('Tu mes más tragón: {0} ({1} visitas) 🔥', [tr(_monthNames[d.busiestMonth! - 1]), d.busiestMonthCount]), style: body),
        ],
      ]),
      if (d.topCuisine != null)
        _slide(const [Color(0xFFFF7A59), Color(0xFFB8576A)], [
          Text(tr('Tu cocina del año'), style: body),
          const SizedBox(height: 6),
          Text(tr(d.topCuisine!), style: _t(44, w: FontWeight.w900, h: 1.05)),
          const SizedBox(height: 14),
          Text(trf('{0} sitios de {1}. Se nota que te tira.', [d.topCuisineCount, tr(d.topCuisine!).toLowerCase()]), style: body),
        ]),
      if (d.best != null)
        _slide(const [Color(0xFF5B2A6E), Color(0xFF2A1533)], [
          Text(tr('Tu sitio del año'), style: body),
          const SizedBox(height: 6),
          const Text('🏆', style: TextStyle(fontSize: 56)),
          Text(d.best!.name, style: _t(38, w: FontWeight.w900, h: 1.05)),
          const SizedBox(height: 10),
          Text(trf('Le diste un {0} ⭐. Nadie lo superó.', [fmtScore(d.best!.average)]), style: body),
          if (d.mostRepeated != null && d.mostRepeated != d.best) ...[
            const SizedBox(height: 18),
            Text(trf('Y al que más volviste: {0} ({1} veces) 🔁', [d.mostRepeated!.name, d.mostRepeatedCount]), style: body),
          ],
        ]),
      if (d.duels > 0 || d.lists > 0)
        _slide(const [Color(0xFF7A3B6E), Color(0xFFE88A6A)], [
          const Text('⚔️', style: TextStyle(fontSize: 60)),
          const SizedBox(height: 10),
          if (d.duels > 0) Text(trf('{0} duelos', [d.duels]), style: _t(44, w: FontWeight.w900)),
          if (d.lists > 0) Text(trf('{0} listas compartidas', [d.lists]), style: mid),
          const SizedBox(height: 14),
          Text(tr('Porque comer es mejor con piques.'), style: body),
        ]),
      _slide(const [Color(0xFF2A1533), Color(0xFF146150)], [
        Text(tr('Tu perfil de comensal'), style: body),
        const SizedBox(height: 6),
        Text(d.profileEmoji, style: const TextStyle(fontSize: 70)),
        Text(d.profileTitle, style: _t(38, w: FontWeight.w900, h: 1.05)),
        const SizedBox(height: 12),
        if (d.avg != null) Text(trf('Tu nota media del año: {0} ⭐', [fmtScore(d.avg)]), style: body),
      ]),
      // Resumen para compartir.
      Container(
        color: AppColors.aubergine,
        padding: const EdgeInsets.fromLTRB(20, 48, 20, 20),
        child: Column(
          children: [
            Expanded(
              child: FittedBox(
                child: RepaintBoundary(
                  key: _shareKey,
                  child: SizedBox(width: 360, height: 640, child: WrappedSummary(d)),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.peach, foregroundColor: AppColors.aubergine),
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.ios_share_rounded),
                label: Text(tr('Compartir en tu historia')),
              ),
            ),
          ],
        ),
      ),
    ];
  }

}

/// La tarjeta resumen que se comparte (360 × 640, se exporta a 1080 × 1920).
class WrappedSummary extends StatelessWidget {
  final YearData d;
  const WrappedSummary(this.d, {super.key});

  TextStyle _t(double size, {Color color = Colors.white, FontWeight w = FontWeight.w700, double h = 1.15}) =>
      TextStyle(fontSize: size, color: color, fontWeight: w, height: h, decoration: TextDecoration.none);

  @override
  Widget build(BuildContext context) {
    Widget stat(String n, String label) => Expanded(
          child: Column(
            children: [
              Text(n, style: _t(34, w: FontWeight.w900, h: 1)),
              const SizedBox(height: 2),
              Text(label, textAlign: TextAlign.center, style: _t(12, w: FontWeight.w600, color: Colors.white.withValues(alpha: 0.85))),
            ],
          ),
        );
    Widget line(String emoji, String head, String text) => Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: const Color(0x26FFFFFF), borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(head, style: _t(11.5, color: AppColors.peach, w: FontWeight.w800)),
                    Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(15, w: FontWeight.w800)),
                  ],
                ),
              ),
            ],
          ),
        );
    return Material(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1DB98A), Color(0xFF5B2A6E), Color(0xFFFF7A59)],
          ),
        ),
        padding: const EdgeInsets.fromLTRB(22, 28, 22, 20),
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
                  TextSpan(text: tr('Duels'), style: _t(16, w: FontWeight.w800)),
                  TextSpan(text: tr('Eat'), style: _t(16, color: AppColors.peach, w: FontWeight.w800)),
                ])),
              ],
            ),
            const SizedBox(height: 22),
            Text(trf('MI {0}', [d.year]), style: _t(15, color: AppColors.mint, w: FontWeight.w900)),
            Text('${d.profileEmoji} ${d.profileTitle}', style: _t(28, w: FontWeight.w900, h: 1.05)),
            const SizedBox(height: 22),
            Row(children: [
              stat('${d.visits}', tr('visitas')),
              stat('${d.places}', tr('sitios')),
              stat('${d.newPlaces}', tr('nuevos')),
            ]),
            const SizedBox(height: 22),
            if (d.best != null) line('🏆', tr('Mi sitio del año'), '${d.best!.name} · ${fmtScore(d.best!.average)} ⭐'),
            if (d.topCuisine != null) line('🍜', tr('Mi cocina'), tr(d.topCuisine!)),
            if (d.mostRepeated != null) line('🔁', tr('Al que más volví'), '${d.mostRepeated!.name} · ${d.mostRepeatedCount}×'),
            if (d.duels > 0) line('⚔️', tr('Duelos'), trf('{0} este año', [d.duels])),
            const Spacer(),
            Center(
              child: Text(tr('¿Y tú, dónde comiste? duelseat.com'),
                  style: _t(12, w: FontWeight.w600, color: Colors.white.withValues(alpha: 0.8))),
            ),
          ],
        ),
      ),
    );
  }
}

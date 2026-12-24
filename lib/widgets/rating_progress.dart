import 'package:flutter/material.dart';

import '../models/restaurant.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../l10n/i18n.dart';

/// Diferencia entre la primera y la última nota (null si no hay dos notas).
double? ratingDelta(Restaurant r) {
  final t = r.timeline.where((e) => e.average != null).toList();
  if (t.length < 2) return null;
  return t.last.average! - t.first.average!;
}

/// Evolución de tu nota en cada visita: gráfica y lista de visitas.
class RatingProgress extends StatelessWidget {
  final Restaurant r;
  const RatingProgress(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    final points = r.timeline.where((e) => e.average != null).toList();
    final visits = [...r.visitDates]..sort();
    if (points.length < 2 && visits.length < 2) return const SizedBox.shrink();
    final delta = ratingDelta(r);
    final outline = Theme.of(context).colorScheme.outline;
    String? deltaText;
    Color deltaColor = outline;
    if (delta != null) {
      if (delta.abs() < 0.05) {
        deltaText = 'Igual que la primera vez';
      } else if (delta > 0) {
        deltaText = 'Ha mejorado ${fmtScore(delta)} desde la primera vez';
        deltaColor = AppColors.mintInk;
      } else {
        deltaText = 'Ha bajado ${fmtScore(-delta)} desde la primera vez';
        deltaColor = const Color(0xFFB3261E);
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Tu evolución'), style: TextStyle(fontWeight: FontWeight.w800)),
          if (deltaText != null)
            Text(deltaText, style: TextStyle(color: deltaColor, fontWeight: FontWeight.w600)),
          if (points.length >= 2) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 110,
              width: double.infinity,
              child: CustomPaint(painter: _LinePainter(points)),
            ),
          ],
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, d) in visits.indexed)
                Chip(
                  visualDensity: VisualDensity.compact,
                  label: Text(_visitLabel(i, d, points)),
                ),
            ],
          ),
          if (points.length < 2)
            Text(tr('Valora en tus próximas visitas para ver cómo cambia.'),
                style: TextStyle(color: outline, fontSize: 13)),
        ],
      ),
    );
  }

  String _visitLabel(int i, DateTime d, List<RatingEntry> points) {
    RatingEntry? e;
    for (final p in points) {
      if (p.date.year == d.year && p.date.month == d.month && p.date.day == d.day) e = p;
    }
    return '${i + 1}ª · ${fmtDate(d)}${e != null ? ' · ${fmtScore(e.average)}' : ''}';
  }
}

class _LinePainter extends CustomPainter {
  final List<RatingEntry> points;
  _LinePainter(this.points);

  @override
  void paint(Canvas canvas, Size size) {
    const left = 22.0, bottom = 18.0, top = 8.0, right = 10.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    final grid = Paint()
      ..color = AppColors.border
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final v in [0, 1, 2, 3, 4, 5]) {
      final y = top + h - h * v / 5;
      canvas.drawLine(Offset(left, y), Offset(size.width - right, y), grid);
      tp.text = TextSpan(
          text: '$v', style: TextStyle(fontSize: 10, color: AppColors.muted));
      tp.layout();
      tp.paint(canvas, Offset(4, y - tp.height / 2));
    }
    final t0 = points.first.date.millisecondsSinceEpoch.toDouble();
    final t1 = points.last.date.millisecondsSinceEpoch.toDouble();
    final span = (t1 - t0).abs() < 1 ? 1.0 : t1 - t0;
    Offset at(RatingEntry e) => Offset(
          left + w * ((e.date.millisecondsSinceEpoch - t0) / span),
          top + h - h * (e.average!.clamp(0, 5) / 5),
        );
    final line = Paint()
      ..color = AppColors.aubergineSoft
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path()..moveTo(at(points.first).dx, at(points.first).dy);
    for (final e in points.skip(1)) {
      path.lineTo(at(e).dx, at(e).dy);
    }
    canvas.drawPath(path, line);
    final dot = Paint()..color = AppColors.peach;
    final ring = Paint()
      ..color = AppColors.aubergineSoft
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final e in points) {
      canvas.drawCircle(at(e), 5, dot);
      canvas.drawCircle(at(e), 5, ring);
    }
    for (final e in [points.first, points.last]) {
      tp.text = TextSpan(
          text: '${e.date.month}/${e.date.year % 100}',
          style: TextStyle(fontSize: 10, color: AppColors.muted));
      tp.layout();
      final x = (at(e).dx - tp.width / 2).clamp(0.0, size.width - tp.width);
      tp.paint(canvas, Offset(x, size.height - tp.height));
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.points != points;
}

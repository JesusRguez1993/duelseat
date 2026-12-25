import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Piezas del panel de administración: tarjetas de cifras, gráficos de líneas y barras,
/// rankings, embudo y mapa de calor de cohortes. Dibujados a mano (sin dependencias).

String fmtInt(num? v) {
  if (v == null) return '—';
  final s = v.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return v < 0 ? '-$b' : b.toString();
}

String fmtPct(num? v, [int decimals = 0]) =>
    v == null ? '—' : '${(v * 100).toStringAsFixed(decimals)} %';

/// Una cifra destacada con su variación respecto al periodo anterior.
class KpiTile extends StatelessWidget {
  final String label;
  final String value;
  final double? delta; // variación relativa (0,12 = +12 %)
  final String? hint;
  final List<double>? spark;
  final IconData? icon;

  const KpiTile({
    super.key,
    required this.label,
    required this.value,
    this.delta,
    this.hint,
    this.spark,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final up = (delta ?? 0) >= 0;
    final dColor = delta == null
        ? AppColors.muted
        : (delta!.abs() < 0.005 ? AppColors.muted : (up ? AppColors.mintInk : const Color(0xFFD0505C)));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: AppColors.muted),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.ink, height: 1.1)),
              ),
              if (delta != null) ...[
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(
                    '${up ? '▲' : '▼'} ${(delta!.abs() * 100).toStringAsFixed(delta!.abs() < 0.1 ? 1 : 0)} %',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: dColor),
                  ),
                ),
              ],
            ],
          ),
          if (spark != null && spark!.length > 1) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 26,
              child: CustomPaint(
                size: Size.infinite,
                painter: _LinePainter([spark!], [AppColors.aubergineSoft], fill: true, axis: false),
              ),
            ),
          ],
          if (hint != null) ...[
            const SizedBox(height: 4),
            Text(hint!, style: TextStyle(fontSize: 11, color: AppColors.muted)),
          ],
        ],
      ),
    );
  }
}

/// Rejilla de tarjetas que se adapta al ancho (2, 3 o 4 columnas).
class KpiGrid extends StatelessWidget {
  final List<Widget> children;
  const KpiGrid(this.children, {super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 900 ? 4 : (c.maxWidth > 560 ? 3 : 2);
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [for (final k in children) SizedBox(width: w, child: k)],
      );
    });
  }
}

/// Tarjeta con título, subtítulo opcional y contenido.
class PanelCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;
  final EdgeInsets padding;

  const PanelCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 14, 16, 16),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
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
                    Text(title,
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: AppColors.ink)),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(subtitle!, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// Leyenda pequeña: punto de color + nombre.
class ChartLegend extends StatelessWidget {
  final List<(String, Color)> items;
  const ChartLegend(this.items, {super.key});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final (name, color) in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 5),
            Text(name, style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ]),
      ],
    );
  }
}

/// Gráfico de líneas con eje, etiquetas de inicio/fin y toque para ver el valor.
class LineChart extends StatefulWidget {
  final List<List<double>> series;
  final List<Color> colors;
  final List<String> labels; // una por punto (p. ej. fechas)
  final List<String>? names;
  final double height;
  final bool fill;
  final String Function(double)? format;

  const LineChart({
    super.key,
    required this.series,
    required this.colors,
    required this.labels,
    this.names,
    this.height = 170,
    this.fill = true,
    this.format,
  });

  @override
  State<LineChart> createState() => _LineChartState();
}

class _LineChartState extends State<LineChart> {
  int? _hover;

  @override
  Widget build(BuildContext context) {
    final n = widget.labels.length;
    final fmt = widget.format ?? (v) => fmtInt(v);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 20,
          child: _hover == null || _hover! >= n
              ? (widget.names == null
                  ? const SizedBox()
                  : ChartLegend([
                      for (var i = 0; i < widget.names!.length; i++) (widget.names![i], widget.colors[i]),
                    ]))
              : Text(
                  '${widget.labels[_hover!]} · ${[
                    for (var i = 0; i < widget.series.length; i++)
                      '${widget.names != null ? '${widget.names![i]} ' : ''}${fmt(widget.series[i][_hover!])}'
                  ].join(' · ')}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, c) {
          void pick(Offset p) {
            if (n == 0) return;
            final i = ((p.dx - _LinePainter.left) / math.max(1, c.maxWidth - _LinePainter.left) * (n - 1)).round();
            setState(() => _hover = i.clamp(0, n - 1));
          }

          return GestureDetector(
            onTapDown: (d) => pick(d.localPosition),
            onHorizontalDragUpdate: (d) => pick(d.localPosition),
            onHorizontalDragEnd: (_) => setState(() => _hover = null),
            child: MouseRegion(
              onHover: (e) => pick(e.localPosition),
              onExit: (_) => setState(() => _hover = null),
              child: SizedBox(
                height: widget.height,
                width: c.maxWidth,
                child: CustomPaint(
                  painter: _LinePainter(widget.series, widget.colors,
                      fill: widget.fill, hover: _hover, format: fmt),
                ),
              ),
            ),
          );
        }),
        if (n > 1)
          Padding(
            padding: const EdgeInsets.only(left: _LinePainter.left, top: 4),
            child: Row(
              children: [
                Text(widget.labels.first, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                const Spacer(),
                if (n > 4) Text(widget.labels[n ~/ 2], style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
                const Spacer(),
                Text(widget.labels.last, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ],
            ),
          ),
      ],
    );
  }
}

class _LinePainter extends CustomPainter {
  static const left = 34.0;
  final List<List<double>> series;
  final List<Color> colors;
  final bool fill;
  final bool axis;
  final int? hover;
  final String Function(double)? format;

  _LinePainter(this.series, this.colors, {this.fill = false, this.axis = true, this.hover, this.format});

  @override
  void paint(Canvas canvas, Size size) {
    final all = series.expand((s) => s).toList();
    if (all.isEmpty) return;
    var maxV = all.reduce(math.max);
    if (maxV <= 0) maxV = 1;
    maxV = _nice(maxV);
    final l = axis ? left : 0.0;
    final w = size.width - l;
    final h = size.height - (axis ? 4 : 0);
    if (axis) {
      final grid = Paint()
        ..color = AppColors.border
        ..strokeWidth = 1;
      for (var i = 0; i <= 3; i++) {
        final y = h - h * i / 3;
        canvas.drawLine(Offset(l, y), Offset(size.width, y), grid);
        final tp = TextPainter(
          text: TextSpan(
              text: (format ?? (v) => fmtInt(v))(maxV * i / 3),
              style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: left - 4);
        tp.paint(canvas, Offset(left - 4 - tp.width, y - tp.height / 2));
      }
    }
    for (var s = 0; s < series.length; s++) {
      final vs = series[s];
      if (vs.length < 2) continue;
      final pts = [
        for (var i = 0; i < vs.length; i++) Offset(l + w * i / (vs.length - 1), h - h * (vs[i] / maxV)),
      ];
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        final p0 = pts[i - 1], p1 = pts[i];
        final mx = (p0.dx + p1.dx) / 2;
        path.cubicTo(mx, p0.dy, mx, p1.dy, p1.dx, p1.dy);
      }
      final color = colors[s % colors.length];
      if (fill && s == 0) {
        final area = Path.from(path)
          ..lineTo(pts.last.dx, h)
          ..lineTo(pts.first.dx, h)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0.02)],
            ).createShader(Rect.fromLTWH(0, 0, size.width, h)),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = axis ? 2.2 : 1.6
          ..strokeCap = StrokeCap.round,
      );
      if (hover != null && hover! < pts.length) {
        canvas.drawCircle(pts[hover!], 4.5, Paint()..color = color);
        canvas.drawCircle(pts[hover!], 2, Paint()..color = AppColors.surface);
      }
    }
    if (hover != null && series.isNotEmpty && series.first.length > 1) {
      final x = l + w * hover! / (series.first.length - 1);
      canvas.drawLine(Offset(x, 0), Offset(x, h), Paint()..color = AppColors.muted.withValues(alpha: 0.35));
    }
  }

  static double _nice(double v) {
    final e = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final m in [1, 1.5, 2, 3, 5, 10]) {
      if (v <= m * e) return m * e;
    }
    return 10 * e;
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}

/// Barras verticales (una serie), resaltando la última.
class BarChart extends StatelessWidget {
  final List<double> values;
  final List<String> labels;
  final double height;
  final Color? color;
  final bool showValues;

  const BarChart({
    super.key,
    required this.values,
    required this.labels,
    this.height = 140,
    this.color,
    this.showValues = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(painter: _BarsPainter(values, color ?? AppColors.aubergineSoft, showValues)),
        ),
        const SizedBox(height: 4),
        if (labels.length <= 12)
          Row(children: [
            for (final l in labels)
              Expanded(
                child: Text(l,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(fontSize: 10, color: AppColors.muted)),
              ),
          ])
        else
          Row(children: [
            Text(labels.first, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
            const Spacer(),
            Text(labels.last, style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
          ]),
      ],
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> values;
  final Color color;
  final bool showValues;
  _BarsPainter(this.values, this.color, this.showValues);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final maxV = math.max(1.0, values.reduce(math.max));
    final n = values.length;
    final slot = size.width / n;
    final gap = math.min(6.0, slot * 0.25);
    final top = showValues ? 14.0 : 0.0;
    for (var i = 0; i < n; i++) {
      final h = (values[i] / maxV) * (size.height - top);
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(i * slot + gap / 2, size.height - math.max(h, 2), slot - gap, math.max(h, 2)),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      );
      canvas.drawRRect(rect, Paint()..color = i == n - 1 ? AppColors.peach : color);
      if (showValues && values[i] > 0) {
        final tp = TextPainter(
          text: TextSpan(text: fmtInt(values[i]), style: TextStyle(fontSize: 9.5, color: AppColors.muted)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(i * slot + slot / 2 - tp.width / 2, size.height - h - tp.height - 1));
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => true;
}

/// Lista con barra horizontal proporcional (rankings, plataformas, cocinas).
class HBarList extends StatelessWidget {
  final List<(String, double, String)> rows; // nombre, valor, texto a la derecha
  final Color? color;
  final void Function(int)? onTap;

  const HBarList(this.rows, {super.key, this.color, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return Text('Sin datos todavía.', style: TextStyle(color: AppColors.muted, fontSize: 13));
    }
    final maxV = rows.map((r) => r.$2).fold<double>(0, math.max);
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap == null ? null : () => onTap!(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(rows[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: AppColors.ink, fontWeight: FontWeight.w600)),
                    ),
                    Text(rows[i].$3,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.ink)),
                    if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.muted),
                  ]),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: maxV <= 0 ? 0 : rows[i].$2 / maxV,
                      minHeight: 6,
                      backgroundColor: AppColors.lavender,
                      color: color ?? AppColors.aubergineSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Embudo: cada paso con su % sobre el primero y sobre el anterior.
class FunnelChart extends StatelessWidget {
  final List<(String, num)> steps;
  const FunnelChart(this.steps, {super.key});

  @override
  Widget build(BuildContext context) {
    if (steps.isEmpty) return const SizedBox();
    final first = steps.first.$2 <= 0 ? 1 : steps.first.$2;
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: LayoutBuilder(builder: (context, c) {
              final f = (steps[i].$2 / first).clamp(0.0, 1.0).toDouble();
              final prev = i == 0 ? null : steps[i - 1].$2;
              return Stack(
                children: [
                  Container(
                    height: 38,
                    width: c.maxWidth,
                    decoration: BoxDecoration(color: AppColors.lavender, borderRadius: BorderRadius.circular(10)),
                  ),
                  Container(
                    height: 38,
                    width: math.max(6, c.maxWidth * f),
                    decoration: BoxDecoration(
                      color: Color.lerp(AppColors.aubergineSoft, AppColors.peach, i / math.max(1, steps.length - 1))!
                          .withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(children: [
                        Expanded(
                          child: Text(steps[i].$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: f > 0.45 ? Colors.white : AppColors.ink)),
                        ),
                        Text(
                          '${fmtInt(steps[i].$2)} · ${fmtPct(f)}'
                          '${prev != null && prev > 0 ? '  (${fmtPct(steps[i].$2 / prev)} del paso anterior)' : ''}',
                          style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                        ),
                      ]),
                    ),
                  ),
                ],
              );
            }),
          ),
      ],
    );
  }
}

/// Mapa de calor de cohortes semanales: fila = semana de alta, columna = semana k.
class CohortHeatmap extends StatelessWidget {
  final List<Map<String, dynamic>> cohorts; // {week, size, weeks: [rate|null]}
  const CohortHeatmap(this.cohorts, {super.key});

  @override
  Widget build(BuildContext context) {
    if (cohorts.isEmpty) {
      return Text('Sin datos todavía.', style: TextStyle(color: AppColors.muted, fontSize: 13));
    }
    final cols = cohorts.map((c) => (c['weeks'] as List?)?.length ?? 0).fold<int>(0, math.max);
    TextStyle head = TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w700);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            SizedBox(width: 84, child: Text('Semana', style: head)),
            SizedBox(width: 40, child: Text('Altas', style: head, textAlign: TextAlign.right)),
            const SizedBox(width: 8),
            for (var k = 0; k < cols; k++)
              SizedBox(width: 46, child: Text('S$k', style: head, textAlign: TextAlign.center)),
          ]),
          const SizedBox(height: 4),
          for (final c in cohorts)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(children: [
                SizedBox(
                  width: 84,
                  child: Text(_shortDay((c['week'] ?? '').toString()),
                      style: TextStyle(fontSize: 12, color: AppColors.ink)),
                ),
                SizedBox(
                  width: 40,
                  child: Text(fmtInt(c['size'] as num?),
                      textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: AppColors.ink)),
                ),
                const SizedBox(width: 8),
                for (var k = 0; k < cols; k++) _cell(((c['weeks'] as List?) ?? const []).elementAtOrNull(k) as num?, (c['size'] as num? ?? 0) > 0),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _cell(num? v, bool hasPeople) {
    final t = (v ?? 0).toDouble().clamp(0.0, 1.0);
    return Container(
      width: 43,
      height: 26,
      margin: const EdgeInsets.only(right: 3),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: v == null
            ? Colors.transparent
            : Color.lerp(AppColors.lavender, AppColors.aubergineSoft, math.sqrt(t)),
        borderRadius: BorderRadius.circular(6),
        border: v == null ? Border.all(color: AppColors.border) : null,
      ),
      child: Text(
        v == null ? (hasPeople ? '' : '·') : '${(t * 100).round()}%',
        style: TextStyle(
            fontSize: 10.5, fontWeight: FontWeight.w700, color: t > 0.45 ? Colors.white : AppColors.ink),
      ),
    );
  }
}

String _shortDay(String key) {
  if (key.length < 10) return key;
  const m = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  final mi = int.tryParse(key.substring(5, 7)) ?? 1;
  return '${int.tryParse(key.substring(8, 10)) ?? ''} ${m[(mi - 1).clamp(0, 11)]}';
}

/// "2026-12-25" → "25 dic".
String shortDay(String key) => _shortDay(key);

/// "2026-12" → "dic 26".
String shortMonth(String key) {
  if (key.length < 7) return key;
  const m = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  final mi = int.tryParse(key.substring(5, 7)) ?? 1;
  return '${m[(mi - 1).clamp(0, 11)]} ${key.substring(2, 4)}';
}

/// Pastilla pequeña de estado (verde, ámbar, rojo o neutra).
class StatusPill extends StatelessWidget {
  final String text;
  final int level; // 0 ok, 1 aviso, 2 mal, -1 neutro
  const StatusPill(this.text, {super.key, this.level = -1});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (level) {
      0 => (AppColors.mintSoft, AppColors.mintInk),
      1 => (AppColors.peachSoft, AppColors.peachInk),
      2 => (const Color(0x33D0505C), const Color(0xFFD0505C)),
      _ => (AppColors.lavender, AppColors.lavenderInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
    );
  }
}

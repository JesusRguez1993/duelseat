import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// Métricas agregadas (las calcula cada día GitHub Actions en stats/latest).
/// Solo visible para administradores.
class AdminMetricsScreen extends StatefulWidget {
  const AdminMetricsScreen({super.key});

  @override
  State<AdminMetricsScreen> createState() => _AdminMetricsScreenState();
}

num _n(Map<String, dynamic>? m, String k) => (m?[k] as num?) ?? 0;
Map<String, dynamic>? _m(Map<String, dynamic>? m, String k) =>
    m?[k] is Map ? Map<String, dynamic>.from(m![k] as Map) : null;

String _pct(num? v) => v == null ? '—' : '${(v * 100).round()} %';

class _AdminMetricsScreenState extends State<AdminMetricsScreen> {
  late final Stream<Map<String, dynamic>?> _stream = Db.latestStatsStream();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Métricas'))),
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text(trf('Sin acceso o error: {0}', [snap.error])));
          }
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snap.data;
          if (s == null) {
            return EmptyState(
              emoji: '📈',
              title: tr('Aún no hay métricas'),
              message: tr('Se calculan una vez al día. También puedes lanzarlas a mano '
                  'en GitHub: Actions → Métricas diarias → Run workflow.'),
            );
          }
          final gen = s['generatedAt'] is Timestamp
              ? (s['generatedAt'] as Timestamp).toDate()
              : null;
          final u = _m(s, 'users');
          final r = _m(s, 'retention');
          final d = _m(s, 'duels');
          final rs = _m(s, 'restaurants');
          final so = _m(s, 'social');
          final mo = _m(s, 'monetization');
          final series = (s['dauSeries'] as List?)
                  ?.whereType<Map>()
                  .map((e) => (_n(Map<String, dynamic>.from(e), 'value')).toDouble())
                  .toList() ??
              const <double>[];
          final top = (mo?['topBooked'] as List?)?.whereType<Map>().toList() ?? const [];

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 40),
                children: [
                  Text(
                    'Actualizado: ${gen == null ? '—' : '${fmtDate(gen)} ${gen.hour.toString().padLeft(2, '0')}:${gen.minute.toString().padLeft(2, '0')}'}',
                    style: TextStyle(color: AppColors.muted),
                  ),
                  SectionTitle(tr('Usuarios')),
                  _grid([
                    ('Registrados', '${_n(u, 'total')}'),
                    ('Nuevos 7 días', '${_n(u, 'new7')}'),
                    ('Activos hoy', '${_n(u, 'dau')}'),
                    ('Activos 7 días', '${_n(u, 'wau')}'),
                    ('Activos 30 días', '${_n(u, 'mau')}'),
                    ('Enganche DAU/MAU', _pct(u?['stickiness'] as num?)),
                  ]),
                  if (series.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(tr('Activos por día (30 días)'),
                                style: TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 90,
                              child: CustomPaint(
                                size: Size.infinite,
                                painter: _BarsPainter(series),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  SectionTitle(tr('Retención')),
                  _grid([
                    ('Día 1', _pct(r?['d1'] as num?)),
                    ('Día 7', _pct(r?['d7'] as num?)),
                    ('Día 30', _pct(r?['d30'] as num?)),
                  ]),
                  SectionTitle(tr('Duelos (30 días)')),
                  _grid([
                    ('Creados', '${_n(d, 'created30')}'),
                    ('Empezados', '${_n(d, 'started30')}'),
                    ('Terminados', '${_n(d, 'finished30')}'),
                    ('Finalización', _pct(d?['completionRate'] as num?)),
                    ('Participantes medios', fmtScore((d?['avgParticipants'] as num?)?.toDouble())),
                    ('En marcha ahora', '${_n(d, 'active')}'),
                  ]),
                  SectionTitle(tr('Restaurantes')),
                  _grid([
                    ('Guardados', '${_n(rs, 'saved')}'),
                    ('Visitados', '${_n(rs, 'visited')}'),
                    ('Valoraciones', '${_n(rs, 'ratings')}'),
                    ('Con ubicación', _pct(rs?['withLocationPct'] as num?)),
                    ('Con Media DuelsEat', '${_n(rs, 'withCommunityScore')}'),
                  ]),
                  SectionTitle(tr('Social')),
                  _grid([
                    ('Amistades', '${_n(so, 'friendships')}'),
                    ('Con algún amigo', _pct(so?['withFriendsPct'] as num?)),
                    ('Uniones por código (30 d)', '${_n(so, 'joins30')}'),
                    ('Listas compartidas', '${_n(so, 'sharedLists')}'),
                  ]),
                  SectionTitle(tr('Monetización (30 días)')),
                  _grid([
                    ('Clics en Reservar', '${_n(mo, 'bookingClicks30')}'),
                    ('Interés en bono: sí', '${_n(mo, 'voucherYes30')}'),
                    ('Interés en bono: no', '${_n(mo, 'voucherNo30')}'),
                  ]),
                  if (top.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Card(
                      child: Column(
                        children: [
                          ListTile(
                            title: Text(tr('Más clics en Reservar'),
                                style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          for (final t in top)
                            ListTile(
                              dense: true,
                              title: Text((t['name'] ?? t['osmId'] ?? '—').toString()),
                              trailing: Text('${t['count'] ?? 0}',
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                        ],
                      ),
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

  Widget _grid(List<(String, String)> items) {
    return LayoutBuilder(builder: (context, c) {
      final cols = c.maxWidth > 560 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (label, value) in items)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 12, color: AppColors.muted)),
                  const SizedBox(height: 2),
                  Text(value,
                      style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
        ],
      );
    });
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> values;
  _BarsPainter(this.values);

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final max = values.reduce((a, b) => a > b ? a : b);
    final n = values.length;
    final gap = 3.0;
    final w = (size.width - gap * (n - 1)) / n;
    final p = Paint()..color = AppColors.aubergineSoft;
    final last = Paint()..color = AppColors.peach;
    for (var i = 0; i < n; i++) {
      final h = max == 0 ? 0.0 : (values[i] / max) * size.height;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * (w + gap), size.height - h, w, h < 2 ? 2 : h),
        const Radius.circular(3),
      );
      canvas.drawRRect(rect, i == n - 1 ? last : p);
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.values != values;
}

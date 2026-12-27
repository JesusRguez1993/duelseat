import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/db.dart';
import '../theme.dart';
import '../widgets/admin_charts.dart';
import '../widgets/common.dart';

/// Pestaña "Web" del panel: tráfico de duelseat.com (medición propia sin cookies) y
/// apariciones en Google (Search Console). Lo calcula cada día tool/metrics/web.mjs en
/// stats/web; aquí solo se pinta.
class AdminWebTab extends StatefulWidget {
  const AdminWebTab({super.key});
  @override
  State<AdminWebTab> createState() => _AdminWebTabState();
}

Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _l(Object? v) =>
    v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
double _d(Object? v) => (v as num?)?.toDouble() ?? 0;

class _AdminWebTabState extends State<AdminWebTab> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _stream =
      Db.fs.collection('stats').doc('web').snapshots();
  int _range = 30;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Sin acceso o error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final s = snap.data!.data();
        if (s == null) {
          return const EmptyState(
            emoji: '🌐',
            title: 'Aún no hay datos de la web',
            message: 'Se calculan una vez al día con las métricas. Las visitas empiezan a contar '
                'en cuanto la web publicada incluya la medición.',
          );
        }
        final own = _m(s['own']);
        final gsc = _m(s['gsc']);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
              children: [
                _rangePicker(),
                ..._ownSection(own),
                const SizedBox(height: 8),
                ..._gscSection(gsc),
                const SizedBox(height: 14),
                Text(
                  'Medición propia sin cookies ni identificadores: cada página vista cuenta, y una sesión '
                  'es la primera página de una visita en esa pestaña. El país sale de la zona horaria del '
                  'navegador (aproximado). Search Console va con 2–3 días de retraso.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _rangePicker() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 7, label: Text('7 días')),
            ButtonSegment(value: 30, label: Text('30 días')),
            ButtonSegment(value: 90, label: Text('90 días')),
          ],
          selected: {_range},
          onSelectionChanged: (v) => setState(() => _range = v.first),
        ),
      );

  List<Widget> _ownSection(Map<String, dynamic> own) {
    final series = _l(own['series']);
    final cut = series.length > _range ? series.sublist(series.length - _range) : series;
    final prev = series.length >= 2 * _range ? series.sublist(series.length - 2 * _range, series.length - _range) : const <Map<String, dynamic>>[];
    double sum(List<Map<String, dynamic>> l, String k) => l.fold(0.0, (a, e) => a + _d(e[k]));
    double? delta(String k) {
      final p = sum(prev, k);
      return p <= 0 ? null : (sum(cut, k) - p) / p;
    }

    final ses = sum(cut, 'ses'), pv = sum(cut, 'pv'), conv = sum(cut, 'conv');
    List<(String, double, String)> rows(String key, {String Function(String)? name}) => [
          for (final r in _l(own[key])) (name != null ? name('${r['k']}') : '${r['k']}', _d(r['v']), fmtInt(r['v'] as num?)),
        ];
    return [
      KpiGrid([
        KpiTile(label: 'Visitas (sesiones)', value: fmtInt(ses), delta: delta('ses'), spark: [for (final e in cut) _d(e['ses'])], icon: Icons.people_alt_outlined),
        KpiTile(label: 'Páginas vistas', value: fmtInt(pv), delta: delta('pv'), spark: [for (final e in cut) _d(e['pv'])], icon: Icons.visibility_outlined),
        KpiTile(label: 'Páginas por visita', value: ses > 0 ? (pv / ses).toStringAsFixed(1) : '–', icon: Icons.layers_outlined),
        KpiTile(label: 'Conversiones', value: fmtInt(conv), delta: delta('conv'),
            hint: ses > 0 ? '${fmtPct(conv / ses, 1)} de las visitas' : null, icon: Icons.flag_outlined),
      ]),
      PanelCard(
        title: 'Visitas y páginas vistas por día',
        child: LineChart(
          series: [for (final k in ['ses', 'pv']) [for (final e in cut) _d(e[k])]],
          colors: [AppColors.aubergine, AppColors.peach],
          names: const ['Visitas', 'Páginas vistas'],
          labels: [for (final e in cut) shortDay('${e['day']}')],
        ),
      ),
      PanelCard(title: 'De dónde llegan (30 días)', subtitle: 'Primera página de cada visita', child: HBarList(rows('channels'))),
      PanelCard(title: 'Webs y buscadores de procedencia', child: HBarList(rows('referrers'))),
      if (_l(own['campaigns']).isNotEmpty) PanelCard(title: 'Campañas (utm)', child: HBarList(rows('campaigns'))),
      PanelCard(title: 'Páginas más vistas', child: HBarList(rows('pages'))),
      PanelCard(title: 'Páginas de entrada', subtitle: 'Por dónde empiezan las visitas', child: HBarList(rows('entries'))),
      PanelCard(title: 'Qué pulsan', subtitle: 'Botones y enlaces principales · página', child: HBarList(rows('clicks'))),
      PanelCard(
        title: 'Conversiones (30 días)',
        subtitle: 'prueba = preregistro · alta_restaurante = formulario de restaurantes',
        child: HBarList(rows('conversions')),
      ),
      PanelCard(title: 'Dispositivo', child: HBarList(rows('devices'))),
      PanelCard(title: 'País (aproximado)', child: HBarList(rows('countries'))),
      PanelCard(title: 'Idioma del navegador', child: HBarList(rows('langs'))),
    ];
  }

  List<Widget> _gscSection(Map<String, dynamic> g) {
    if (g['ok'] != true) {
      return [
        PanelCard(
          title: 'Google Search Console',
          subtitle: (g['reason'] ?? 'Aún no conectado.').toString(),
          child: const Text('Cuando la cuenta de servicio tenga acceso a la propiedad, aquí verás impresiones, '
              'clics, posición media y las búsquedas por las que apareces.'),
        ),
      ];
    }
    final series = _l(g['series']);
    final cut = series.length > _range ? series.sublist(series.length - _range) : series;
    List<(String, double, String)> rows(String key, {bool path = false}) => [
          for (final r in _l(g[key]))
            (
              path ? '${r['k']}'.replaceFirst(RegExp(r'^https?://[^/]+'), '') : '${r['k']}',
              _d(r['imp']),
              '${fmtInt(r['imp'] as num?)} imp · ${fmtInt(r['clicks'] as num?)} clics · pos. ${r['pos']}',
            ),
        ];
    return [
      KpiGrid([
        KpiTile(label: 'Impresiones en Google (28 días)', value: fmtInt(g['impressions28'] as num?), icon: Icons.search),
        KpiTile(label: 'Clics desde Google (28 días)', value: fmtInt(g['clicks28'] as num?), icon: Icons.ads_click),
        KpiTile(label: 'CTR', value: fmtPct(g['ctr28'] as num?, 1), icon: Icons.percent),
        KpiTile(label: 'Datos hasta', value: '${g['until'] ?? ''}', icon: Icons.event),
      ]),
      PanelCard(
        title: 'Google: impresiones y clics por día',
        child: LineChart(
          series: [for (final k in ['imp', 'clicks']) [for (final e in cut) _d(e[k])]],
          colors: [AppColors.lavenderInk, AppColors.aubergine],
          names: const ['Impresiones', 'Clics'],
          labels: [for (final e in cut) shortDay('${e['day']}')],
        ),
      ),
      PanelCard(title: 'Búsquedas por las que apareces', subtitle: 'Últimos 28 días, por impresiones', child: HBarList(rows('queries'))),
      PanelCard(title: 'Páginas en Google', child: HBarList(rows('pages', path: true))),
      PanelCard(title: 'Países en Google', child: HBarList(rows('countries'))),
      PanelCard(title: 'Dispositivos en Google', child: HBarList(rows('devices'))),
    ];
  }
}

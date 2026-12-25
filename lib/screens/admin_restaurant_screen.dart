import 'package:flutter/material.dart';

import '../models/category.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/admin_charts.dart';

/// Ficha de un restaurante en el panel de administración (restaurantPanel/{id}).
/// Todo agregado y solo si hay 5 personas o más. Es la base del panel que verán los
/// restaurantes más adelante.
class AdminRestaurantScreen extends StatefulWidget {
  final String id;
  final Map<String, dynamic>? preview;
  const AdminRestaurantScreen({super.key, required this.id, this.preview});

  @override
  State<AdminRestaurantScreen> createState() => _AdminRestaurantScreenState();
}

num _n(Map<String, dynamic> m, String k) => (m[k] as num?) ?? 0;
Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

class _AdminRestaurantScreenState extends State<AdminRestaurantScreen> {
  late final Future<Map<String, dynamic>?> _doc = Db.restaurantPanelDoc(widget.id);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text((widget.preview?['name'] ?? 'Restaurante').toString())),
      body: FutureBuilder<Map<String, dynamic>?>(
        future: _doc,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) return Center(child: Text('No se pudo cargar: ${snap.error}'));
          final r = snap.data;
          if (r == null) {
            return const Center(child: Text('Este sitio ya no llega a 5 personas.'));
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
                children: _content(r),
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _content(Map<String, dynamic> r) {
    final overall = (r['overall'] as num?)?.toDouble();
    final cats = _m(r['categories']);
    final hist = (r['histogram'] as List?)?.map((e) => (e as num? ?? 0).toDouble()).toList();
    final months = (r['months'] as List?)?.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() ?? const [];
    final contact = _m(r['contact30']);
    final reco = _m(r['reco30']);
    final views = _n(r, 'views30');
    final viewers = _n(r, 'viewers30');
    final updated = r['updatedAt'];
    return [
      // Cabecera
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [AppColors.aubergine, Color(0xFF5B2A6E)]),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text((r['name'] ?? '—').toString(),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if ((r['cuisine'] ?? '').toString().isNotEmpty) r['cuisine'],
                      if ((r['zone'] ?? '').toString().isNotEmpty) r['zone'],
                      r['osmId'],
                    ].join(' · '),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 12.5),
                  ),
                  if (updated != null) ...[
                    const SizedBox(height: 8),
                    Text('Datos del último cálculo diario',
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 11)),
                  ],
                ],
              ),
            ),
            Column(
              children: [
                Text(overall == null ? '—' : fmtScore(overall),
                    style: const TextStyle(color: AppColors.peach, fontSize: 34, fontWeight: FontWeight.w900)),
                Text(
                  overall == null ? 'Sin nota (menos de 5)' : 'Media DuelsEat · ${fmtInt(r['raters'] as num?)} pers.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.75), fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      KpiGrid([
        KpiTile(icon: Icons.people_alt_outlined, label: 'Personas', value: fmtInt(r['people'] as num?),
            hint: 'Lo tienen guardado o lo han valorado'),
        KpiTile(icon: Icons.check_circle_outline, label: 'Han ido', value: fmtInt(r['visited'] as num?)),
        KpiTile(icon: Icons.bookmark_outline, label: 'Quieren ir', value: fmtInt(r['saved'] as num?)),
        KpiTile(icon: Icons.favorite_outline, label: 'Favorito de', value: fmtInt(r['favorites'] as num?)),
        KpiTile(icon: Icons.repeat_rounded, label: 'Visitas apuntadas', value: fmtInt(r['visits'] as num?),
            hint: _n(r, 'visited') > 0 ? '${fmtScore(_n(r, 'visits') / _n(r, 'visited'))} por persona' : null),
        KpiTile(icon: Icons.visibility_outlined, label: 'Fichas vistas (30 d)', value: fmtInt(views),
            hint: '${fmtInt(viewers)} personas'),
        KpiTile(icon: Icons.event_available_outlined, label: 'Reservar (30 d)', value: fmtInt(r['bookings30'] as num?),
            hint: views > 0 ? '${fmtPct(_n(r, 'bookings30') / views, 1)} de las vistas' : null),
        KpiTile(icon: Icons.groups_2_outlined, label: 'En listas y duelos', value: fmtInt(_n(r, 'lists')),
            hint: '${fmtInt(r['duels'] as num?)} duelos'),
      ]),
      if (cats.isNotEmpty)
        PanelCard(
          title: 'Nota por apartado',
          subtitle: 'De 0 a 5 estrellas · media por persona',
          child: Column(children: [
            for (final c in defaultCategories)
              if (cats[c.id] is num) _catBar(c.label, (cats[c.id] as num).toDouble(), c.hintLabel),
          ]),
        ),
      if (hist != null && hist.any((v) => v > 0))
        PanelCard(
          title: 'Reparto de notas',
          subtitle: 'Personas según su nota media (estrellas)',
          child: BarChart(
            values: hist,
            labels: [for (var i = 0; i < hist.length; i++) '$i★'],
            showValues: true,
            color: AppColors.mint,
          ),
        ),
      if (months.isNotEmpty)
        PanelCard(
          title: 'Visitas por mes',
          subtitle: 'Últimos 12 meses',
          child: BarChart(
            values: [for (final m in months) _n(m, 'visits').toDouble()],
            labels: [for (final m in months) shortMonth((m['month'] ?? '').toString())],
            showValues: true,
          ),
        ),
      PanelCard(
        title: 'Interés (30 días)',
        subtitle: 'Cómo llega la gente y qué hace',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            HBarList([
              ('Abren la ficha', views.toDouble(), fmtInt(views)),
              ('Abierto desde recomendaciones', _n(reco, 'open').toDouble(), fmtInt(reco['open'] as num?)),
              ('Guardado desde recomendaciones', _n(reco, 'save').toDouble(), fmtInt(reco['save'] as num?)),
              ('Descartado en recomendaciones', _n(reco, 'hide').toDouble(), fmtInt(reco['hide'] as num?)),
              ('Pulsan Reservar', _n(r, 'bookings30').toDouble(), fmtInt(r['bookings30'] as num?)),
            ]),
          ],
        ),
      ),
      PanelCard(
        title: 'Contacto (30 días)',
        child: HBarList([
          for (final e in (contact.entries.toList()
            ..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0))))
            (_kind(e.key), ((e.value as num?) ?? 0).toDouble(), fmtInt(e.value as num?)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text(
          'Privacidad: cifras agregadas de 5 personas o más, sin nadie que haya pedido no contar. '
          'Nunca se muestra quién ha ido ni sus notas.',
          style: TextStyle(fontSize: 11.5, color: AppColors.muted),
        ),
      ),
    ];
  }

  String _kind(String k) => switch (k) {
        'phone' => 'Llamar',
        'web' => 'Web',
        'map' => 'Cómo llegar',
        'email' => 'Email',
        _ => k,
      };

  Widget _catBar(String label, double v, String? hint) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 150,
            child: Tooltip(
              message: hint ?? '',
              child: Text(label, style: TextStyle(fontSize: 13, color: AppColors.ink, fontWeight: FontWeight.w600)),
            ),
          ),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: (v / 5).clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: AppColors.lavender,
                color: v >= 4 ? AppColors.mint : (v >= 3 ? AppColors.peach : const Color(0xFFD0505C)),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(fmtScore(v),
                textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}

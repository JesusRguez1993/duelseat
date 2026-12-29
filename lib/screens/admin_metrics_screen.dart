import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../firebase_options.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/admin_charts.dart';
import '../widgets/common.dart';
import 'admin_inbox.dart';
import 'admin_web.dart';
import 'admin_restaurant_screen.dart';

/// Panel de administración: cifras de negocio, usuarios, uso, restaurantes, ingresos y
/// estado de los datos. Todo sale de stats/latest y restaurantPanel, que calcula cada día
/// GitHub Actions (tool/metrics/compute.mjs) con datos agregados. Solo administradores.
class AdminMetricsScreen extends StatefulWidget {
  const AdminMetricsScreen({super.key});

  @override
  State<AdminMetricsScreen> createState() => _AdminMetricsScreenState();
}

Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _l(Object? v) =>
    v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];
num _n(Map<String, dynamic> m, String k) => (m[k] as num?) ?? 0;

/// Suma de los últimos [days] días de una serie y la del periodo anterior.
(double, double) _window(List<Map<String, dynamic>> series, String k, int days) {
  double cur = 0, prev = 0;
  final n = series.length;
  for (var i = 0; i < n; i++) {
    final v = (series[i][k] as num? ?? 0).toDouble();
    if (i >= n - days) {
      cur += v;
    } else if (i >= n - 2 * days) {
      prev += v;
    }
  }
  return (cur, prev);
}

double? _delta((double, double) w) => w.$2 <= 0 ? null : (w.$1 - w.$2) / w.$2;

List<double> _col(List<Map<String, dynamic>> s, String k, [int last = 30]) =>
    [for (final e in s.skip(s.length > last ? s.length - last : 0)) (e[k] as num? ?? 0).toDouble()];

List<String> _days(List<Map<String, dynamic>> s, [int last = 30]) =>
    [for (final e in s.skip(s.length > last ? s.length - last : 0)) shortDay((e['day'] ?? '').toString())];

class _AdminMetricsScreenState extends State<AdminMetricsScreen> with SingleTickerProviderStateMixin {
  late final Stream<Map<String, dynamic>?> _stream = Db.latestStatsStream();
  late final TabController _tabs = TabController(length: _tabNames.length, vsync: this);
  int _range = 30;

  static const _tabNames = ['Resumen', 'Usuarios', 'Uso', 'Restaurantes', 'Ingresos', 'Datos', 'Web', 'Altas web', 'Prueba', 'Cambios', 'Denuncias', 'Socios'];

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Panel de administración'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [for (final t in _tabNames) Tab(text: t)],
        ),
      ),
      body: StreamBuilder<Map<String, dynamic>?>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Sin acceso o error: ${snap.error}'));
          }
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final s = snap.data;
          if (s == null) {
            return const EmptyState(
              emoji: '📈',
              title: 'Aún no hay métricas',
              message: 'Se calculan una vez al día. También puedes lanzarlas a mano '
                  'en GitHub: Actions → Métricas diarias → Run workflow.',
            );
          }
          return TabBarView(
            controller: _tabs,
            children: [
              _page(s, _summary),
              _page(s, _users),
              _page(s, _usage),
              _RestaurantsTab(stats: s),
              _page(s, _revenue),
              _DataTab(stats: s),
              const AdminWebTab(),
              const AdminOpeningsTab(),
              const AdminSignupsTab(),
              const AdminSuggestionsTab(),
              const AdminReportsTab(),
              const AdminPartnersTab(),
            ],
          );
        },
      ),
    );
  }

  Widget _page(Map<String, dynamic> s, List<Widget> Function(Map<String, dynamic>) build) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
          children: [_header(s), ...build(s)],
        ),
      ),
    );
  }

  Widget _header(Map<String, dynamic> s) {
    final gen = s['generatedAt'] is Timestamp ? (s['generatedAt'] as Timestamp).toDate() : null;
    final age = gen == null ? null : DateTime.now().difference(gen);
    final level = age == null ? 2 : (age.inHours < 30 ? 0 : (age.inHours < 54 ? 1 : 2));
    return Row(
      children: [
        StatusPill((s['env'] ?? kEnv).toString().toUpperCase()),
        const SizedBox(width: 8),
        StatusPill(
          gen == null
              ? 'Sin fecha'
              : 'Actualizado ${fmtDate(gen)} ${gen.hour.toString().padLeft(2, '0')}:${gen.minute.toString().padLeft(2, '0')}',
          level: level,
        ),
        const Spacer(),
        SegmentedButton<int>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: 7, label: Text('7 d')),
            ButtonSegment(value: 30, label: Text('30 d')),
            ButtonSegment(value: 90, label: Text('90 d')),
          ],
          selected: {_range},
          onSelectionChanged: (v) => setState(() => _range = v.first),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ Resumen
  List<Widget> _summary(Map<String, dynamic> s) {
    final u = _m(s['users']);
    final a = _m(s['admin']);
    final series = _l(a['series']);
    final r = _range;
    final signups = _window(series, 'signups', r);
    final visits = _window(series, 'visits', r);
    final ratings = _window(series, 'listRatings', r);
    final bookings = _window(series, 'bookings', r);
    final views = _window(series, 'views', r);
    final ret = _m(s['retention']);
    final duels = _m(s['duels']);
    final rest = _m(s['restaurants']);
    return [
      const SizedBox(height: 12),
      KpiGrid([
        KpiTile(
          icon: Icons.people_alt_outlined,
          label: 'Usuarios registrados',
          value: fmtInt(_n(u, 'total')),
          hint: '+${fmtInt(signups.$1)} en $r días',
          spark: _cumulative(series, _n(u, 'total').toDouble(), r),
        ),
        KpiTile(
          icon: Icons.bolt_outlined,
          label: 'Activos 30 días (MAU)',
          value: fmtInt(_n(u, 'mau')),
          hint: 'Hoy ${fmtInt(_n(u, 'dau'))} · 7 días ${fmtInt(_n(u, 'wau'))}',
          spark: _col(series, 'dau', r),
        ),
        KpiTile(
          icon: Icons.person_add_alt_1_outlined,
          label: 'Altas ($r días)',
          value: fmtInt(signups.$1),
          delta: _delta(signups),
          spark: _col(series, 'signups', r),
        ),
        KpiTile(
          icon: Icons.favorite_outline_rounded,
          label: 'Enganche (DAU/MAU)',
          value: fmtPct(u['stickiness'] as num?),
          hint: 'Retención D7 ${fmtPct(ret['d7'] as num?)}',
        ),
        KpiTile(
          icon: Icons.restaurant_outlined,
          label: 'Visitas apuntadas ($r d)',
          value: fmtInt(visits.$1),
          delta: _delta(visits),
          spark: _col(series, 'visits', r),
        ),
        KpiTile(
          icon: Icons.star_outline_rounded,
          label: 'Notas en listas y duelos',
          value: fmtInt(ratings.$1),
          delta: _delta(ratings),
          spark: _col(series, 'listRatings', r),
        ),
        KpiTile(
          icon: Icons.visibility_outlined,
          label: 'Fichas vistas ($r d)',
          value: fmtInt(views.$1),
          delta: _delta(views),
          spark: _col(series, 'views', r),
        ),
        KpiTile(
          icon: Icons.event_available_outlined,
          label: 'Clics en Reservar ($r d)',
          value: fmtInt(bookings.$1),
          delta: _delta(bookings),
          spark: _col(series, 'bookings', r),
        ),
      ]),
      PanelCard(
        title: 'Actividad diaria',
        subtitle: 'Usuarios activos y altas por día',
        child: LineChart(
          series: [_col(series, 'dau', r), _col(series, 'signups', r)],
          colors: [AppColors.aubergineSoft, AppColors.peach],
          names: const ['Activos', 'Altas'],
          labels: _days(series, r),
        ),
      ),
      PanelCard(
        title: 'Embudo de activación',
        subtitle: 'De registrarse a reservar (todos los usuarios)',
        child: FunnelChart([for (final f in _l(a['funnel'])) ((f['step'] ?? '').toString(), _n(f, 'n'))]),
      ),
      PanelCard(
        title: 'De un vistazo',
        child: KpiGrid([
          KpiTile(label: 'Duelos en marcha', value: fmtInt(_n(duels, 'active'))),
          KpiTile(label: 'Duelos terminados (30 d)', value: fmtInt(_n(duels, 'finished30'))),
          KpiTile(label: 'Sitios guardados', value: fmtInt(_n(rest, 'saved'))),
          KpiTile(label: 'Sitios visitados', value: fmtInt(_n(rest, 'visited'))),
          KpiTile(
              label: 'Votaciones hechas',
              value: fmtInt(_n(rest, 'ratings')),
              hint: '${fmtInt(_n(rest, 'personalRatings'))} en sus sitios · ${fmtInt(_n(rest, 'listRatings'))} en listas y duelos'),
          KpiTile(label: 'Con Media DuelsEat', value: fmtInt(_n(rest, 'withCommunityScore'))),
          KpiTile(label: 'Fichas en el panel', value: fmtInt(_n(a, 'panelCount'))),
        ]),
      ),
    ];
  }

  /// Total acumulado hacia atrás a partir del total de hoy y las altas diarias.
  List<double> _cumulative(List<Map<String, dynamic>> series, double total, int last) {
    final su = _col(series, 'signups', last);
    final out = List<double>.filled(su.length, 0);
    var t = total;
    for (var i = su.length - 1; i >= 0; i--) {
      out[i] = t;
      t -= su[i];
    }
    return out;
  }

  // ----------------------------------------------------------------- Usuarios
  List<Widget> _users(Map<String, dynamic> s) {
    final u = _m(s['users']);
    final ret = _m(s['retention']);
    final a = _m(s['admin']);
    final series = _l(a['series']);
    final so = _m(s['social']);
    final plat = _m(a['platforms']);
    final platTotal = plat.values.whereType<num>().fold<num>(0, (x, y) => x + y);
    final r = _range;
    return [
      const SizedBox(height: 12),
      KpiGrid([
        KpiTile(label: 'Registrados', value: fmtInt(_n(u, 'total'))),
        KpiTile(label: 'Con perfil', value: fmtInt(_n(u, 'profiles'))),
        KpiTile(label: 'Nuevos hoy', value: fmtInt(_n(u, 'new1'))),
        KpiTile(label: 'Nuevos 7 días', value: fmtInt(_n(u, 'new7'))),
        KpiTile(label: 'Nuevos 30 días', value: fmtInt(_n(u, 'new30'))),
        KpiTile(label: 'Activos hoy', value: fmtInt(_n(u, 'dau'))),
        KpiTile(label: 'Activos 7 días', value: fmtInt(_n(u, 'wau'))),
        KpiTile(label: 'Activos 30 días', value: fmtInt(_n(u, 'mau'))),
      ]),
      PanelCard(
        title: 'Crecimiento',
        subtitle: 'Usuarios registrados en total',
        child: LineChart(
          series: [_cumulative(series, _n(u, 'total').toDouble(), r)],
          colors: [AppColors.aubergineSoft],
          labels: _days(series, r),
        ),
      ),
      PanelCard(
        title: 'Retención',
        subtitle: 'Qué parte vuelve tras darse de alta (cohortes de los últimos 120 días)',
        child: KpiGrid([
          KpiTile(label: 'Día 1', value: fmtPct(ret['d1'] as num?), hint: 'de ${fmtInt(ret['d1Eligible'] as num?)}'),
          KpiTile(label: 'Día 7', value: fmtPct(ret['d7'] as num?), hint: 'de ${fmtInt(ret['d7Eligible'] as num?)}'),
          KpiTile(label: 'Día 30', value: fmtPct(ret['d30'] as num?), hint: 'de ${fmtInt(ret['d30Eligible'] as num?)}'),
        ]),
      ),
      PanelCard(
        title: 'Cohortes semanales',
        subtitle: 'Fila: semana de alta. S0 = la misma semana, S1 = la siguiente…',
        child: CohortHeatmap(_l(a['cohorts'])),
      ),
      PanelCard(
        title: 'Plataforma',
        subtitle: 'Usuarios activos en los últimos 30 días',
        child: HBarList([
          for (final e in (plat.entries.toList()..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0))))
            (
              _platformName(e.key),
              ((e.value as num?) ?? 0).toDouble(),
              '${fmtInt(e.value as num?)} · ${fmtPct(platTotal == 0 ? null : ((e.value as num?) ?? 0) / platTotal)}',
            ),
        ]),
      ),
      PanelCard(
        title: 'Social',
        child: KpiGrid([
          KpiTile(label: 'Amistades', value: fmtInt(_n(so, 'friendships'))),
          KpiTile(label: 'Solicitudes pendientes', value: fmtInt(_n(so, 'pendingRequests'))),
          KpiTile(label: 'Con algún amigo', value: fmtPct(so['withFriendsPct'] as num?)),
          KpiTile(label: 'Invitaciones copiadas (30 d)', value: fmtInt(_n(so, 'inviteCopies30'))),
          KpiTile(label: 'Uniones por código (30 d)', value: fmtInt(_n(so, 'joins30'))),
          KpiTile(label: 'Listas compartidas', value: fmtInt(_n(so, 'sharedLists'))),
        ]),
      ),
    ];
  }

  String _platformName(String k) => switch (k) {
        'web' => 'Web',
        'android' => 'Android',
        'ios' => 'iPhone',
        _ => k,
      };

  // ----------------------------------------------------------------------- Uso
  List<Widget> _usage(Map<String, dynamic> s) {
    final a = _m(s['admin']);
    final series = _l(a['series']);
    final d = _m(s['duels']);
    final ev = _m(a['events30']);
    final tot = _m(a['totals']);
    final r = _range;
    const evNames = {
      'place_view': 'Fichas vistas',
      'place_search': 'Búsquedas de sitios',
      'reco_action': 'Acciones en recomendaciones',
      'booking_click': 'Clics en Reservar',
      'contact_click': 'Clics en contacto',
      'invite_copy': 'Invitaciones copiadas',
      'invite_share': 'Enlaces de invitación compartidos',
      'duel_action': 'Acciones en duelos (exprés, revancha…)',
      'maps_click': 'Clics en Google Maps',
      'join_code': 'Uniones por código',
      'voucher_interest': 'Respuestas al bono',
      'startup': 'Aperturas de la app',
    };
    final evRows = ev.entries.toList()..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0));
    return [
      const SizedBox(height: 12),
      PanelCard(
        title: 'Valoraciones',
        subtitle: 'Visitas apuntadas en Mis sitios y notas en listas y duelos',
        child: LineChart(
          series: [_col(series, 'visits', r), _col(series, 'listRatings', r)],
          colors: [AppColors.aubergineSoft, AppColors.mint],
          names: const ['Visitas', 'Notas en listas'],
          labels: _days(series, r),
        ),
      ),
      PanelCard(
        title: 'Búsquedas y fichas',
        child: LineChart(
          series: [_col(series, 'views', r), _col(series, 'searches', r)],
          colors: [AppColors.aubergineSoft, AppColors.peach],
          names: const ['Fichas vistas', 'Búsquedas'],
          labels: _days(series, r),
        ),
      ),
      PanelCard(
        title: 'Duelos (30 días)',
        child: KpiGrid([
          KpiTile(label: 'Creados', value: fmtInt(_n(d, 'created30'))),
          KpiTile(label: 'Empezados', value: fmtInt(_n(d, 'started30'))),
          KpiTile(label: 'Terminados', value: fmtInt(_n(d, 'finished30'))),
          KpiTile(label: 'Se terminan', value: fmtPct(d['completionRate'] as num?)),
          KpiTile(label: 'Participantes medios', value: fmtScore((d['avgParticipants'] as num?)?.toDouble())),
          KpiTile(label: 'En sala de espera', value: fmtInt(_n(d, 'lobby'))),
        ]),
      ),
      if (_m(d['funnel']).isNotEmpty) ...[
        Builder(builder: (_) {
          final f = _m(d['funnel']);
          final st = _m(f['steps']);
          final md = _m(f['medianDays']);
          final rp = _m(f['repeat30']);
          const names = [
            ('created', 'Creados'), ('rival', 'Con algún rival'), ('started', 'Empezados'),
            ('proposal', 'Primera propuesta'), ('visit', 'Primera visita juntos'), ('rating', 'Primera nota'),
            ('finished', 'Terminados'),
          ];
          String days(Object? v) => v == null ? '—' : '${fmtScore((v as num).toDouble())} d';
          return Column(children: [
            PanelCard(
              title: 'Embudo de duelos (90 días)',
              subtitle: 'Dónde se atascan. Cada paso cuenta los duelos que llegan a él.',
              child: HBarList([
                for (final (k, n) in names) (n, ((st[k] as num?) ?? 0).toDouble(), fmtInt(st[k] as num?)),
              ]),
            ),
            PanelCard(
              title: '¿Repiten?',
              subtitle: 'Lo que dice si los duelos funcionan: grupos que empiezan otro en 30 días',
              child: KpiGrid([
                KpiTile(label: 'Grupos que repiten', value: fmtPct(rp['rate'] as num?), hint: '${fmtInt(rp['repeated'] as num?)} de ${fmtInt(rp['groups'] as num?)}'),
                KpiTile(label: 'Hasta la 1.ª propuesta', value: days(md['toFirstProposal'])),
                KpiTile(label: 'Hasta la 1.ª nota', value: days(md['toFirstRating'])),
                KpiTile(label: 'Hasta terminar', value: days(md['toFinish'])),
                KpiTile(label: 'Exprés', value: fmtInt(st['express'] as num?)),
                KpiTile(label: 'Con alguien retirado', value: fmtInt(st['retired'] as num?)),
                KpiTile(label: 'Cerrados por el creador', value: fmtInt(st['ownerClosed'] as num?)),
              ]),
            ),
          ]);
        }),
      ],
      PanelCard(
        title: 'Eventos (30 días)',
        subtitle: 'Lo que más se usa',
        child: HBarList([
          for (final e in evRows)
            (evNames[e.key] ?? e.key, ((e.value as num?) ?? 0).toDouble(), fmtInt(e.value as num?)),
        ]),
      ),
      PanelCard(
        title: 'Contenido',
        child: KpiGrid([
          KpiTile(label: 'Sitios en Mis sitios', value: fmtInt(_n(tot, 'personalRestaurants'))),
          KpiTile(label: 'Listas y duelos', value: fmtInt(_n(tot, 'lists'))),
          KpiTile(label: 'Notas en listas', value: fmtInt(_n(tot, 'listRatings'))),
          KpiTile(label: 'Fuera de estadísticas', value: fmtInt(_n(tot, 'optOut')), hint: 'Han pedido no contar'),
        ]),
      ),
    ];
  }

  // ------------------------------------------------------------------ Ingresos
  List<Widget> _revenue(Map<String, dynamic> s) {
    final a = _m(s['admin']);
    final series = _l(a['series']);
    final mo = _m(s['monetization']);
    final top = _l(_m(a['top'])['booked']);
    final r = _range;
    final yes = _n(mo, 'voucherYes30'), no = _n(mo, 'voucherNo30');
    return [
      const SizedBox(height: 12),
      KpiGrid([
        KpiTile(label: 'Clics en Reservar (30 d)', value: fmtInt(_n(mo, 'bookingClicks30'))),
        KpiTile(label: 'Clics en contacto (30 d)', value: fmtInt(_n(mo, 'contactClicks30'))),
        KpiTile(label: 'Búsquedas (30 d)', value: fmtInt(_n(mo, 'placeSearches30'))),
        KpiTile(
          label: 'Interés en el bono',
          value: fmtPct(yes + no == 0 ? null : yes / (yes + no)),
          hint: '${fmtInt(yes)} sí · ${fmtInt(no)} no',
        ),
      ]),
      PanelCard(
        title: 'Clics en Reservar por día',
        subtitle: 'Es lo que se cobraría por afiliación',
        child: BarChart(values: _col(series, 'bookings', r), labels: _days(series, r)),
      ),
      PanelCard(
        title: 'Restaurantes con más clics en Reservar',
        subtitle: 'Últimos 30 días',
        child: HBarList(
          [for (final t in top) (_label(t), _n(t, 'bookings30').toDouble(), fmtInt(t['bookings30'] as num?))],
          color: AppColors.peach,
          onTap: (i) => _openRestaurant(context, top[i]),
        ),
      ),
      PanelCard(
        title: 'Publicidad',
        subtitle: 'AdSense (web) y AdMob (Android)',
        child: Text(
          'Se mostrará aquí cuando estén conectados. Pasos en el cuaderno → Tareas.',
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
      ),
    ];
  }
}

String _label(Map<String, dynamic> t) {
  final name = (t['name'] ?? '').toString();
  final zone = (t['zone'] ?? '').toString();
  final n = name.isEmpty ? (t['osmId'] ?? '—').toString() : name;
  return zone.isEmpty ? n : '$n · $zone';
}

void _openRestaurant(BuildContext context, Map<String, dynamic> t) {
  final id = (t['id'] ?? (t['osmId'] ?? '').toString().replaceAll('/', '_')).toString();
  Navigator.push(context, MaterialPageRoute(builder: (_) => AdminRestaurantScreen(id: id, preview: t)));
}

// ----------------------------------------------------------------- Restaurantes
class _RestaurantsTab extends StatefulWidget {
  final Map<String, dynamic> stats;
  const _RestaurantsTab({required this.stats});

  @override
  State<_RestaurantsTab> createState() => _RestaurantsTabState();
}

class _RestaurantsTabState extends State<_RestaurantsTab> {
  final _search = TextEditingController();
  String _sort = 'people';
  Future<List<Map<String, dynamic>>>? _results;

  static const _sorts = {
    'people': 'Personas',
    'visited': 'Visitado por',
    'saved': 'Quieren ir',
    'overall': 'Nota',
    'views30': 'Fichas vistas',
    'bookings30': 'Reservar',
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _load() {
    final q = _search.text.trim();
    setState(() {
      _results = q.isEmpty ? Db.restaurantPanelTop(_sort) : Db.restaurantPanelSearch(q);
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = _m(widget.stats['admin']);
    final cuisines = _l(a['topCuisines']);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
          children: [
            Text(
              'Solo aparecen sitios con al menos 5 personas. Las notas, solo si las han dado 5 personas o más.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar restaurante por nombre',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () {
                    _search.clear();
                    _load();
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final e in _sorts.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: _sort == e.key && _search.text.trim().isEmpty,
                      onSelected: (_) {
                        _search.clear();
                        _sort = e.key;
                        _load();
                      },
                    ),
                  ),
              ]),
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _results,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(30),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.hasError) {
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('No se pudo cargar: ${snap.error}'),
                  );
                }
                final rows = snap.data ?? const [];
                if (rows.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      _search.text.trim().isEmpty
                          ? 'Aún no hay restaurantes con 5 personas o más.'
                          : 'Ninguno empieza por "${_search.text.trim()}".',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  );
                }
                return PanelCard(
                  title: _search.text.trim().isEmpty ? 'Ranking por ${_sorts[_sort]!.toLowerCase()}' : 'Resultados',
                  padding: const EdgeInsets.fromLTRB(6, 14, 6, 8),
                  child: Column(children: [
                    for (var i = 0; i < rows.length; i++) _row(context, i + 1, rows[i]),
                  ]),
                );
              },
            ),
            PanelCard(
              title: 'Cocinas más guardadas',
              subtitle: 'Personas distintas con algún sitio de esa cocina',
              child: HBarList([
                for (final c in cuisines)
                  (_cap((c['cuisine'] ?? '').toString()), _n(c, 'users').toDouble(), fmtInt(c['users'] as num?)),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, int pos, Map<String, dynamic> r) {
    final overall = (r['overall'] as num?)?.toDouble();
    final v = switch (_sort) {
      'overall' => overall == null ? '—' : '★ ${fmtScore(overall)}',
      'views30' => fmtInt(r['views30'] as num?),
      'bookings30' => fmtInt(r['bookings30'] as num?),
      'visited' => fmtInt(r['visited'] as num?),
      'saved' => fmtInt(r['saved'] as num?),
      _ => fmtInt(r['people'] as num?),
    };
    return ListTile(
      dense: true,
      onTap: () => _openRestaurant(context, r),
      leading: CircleAvatar(
        radius: 15,
        backgroundColor: pos <= 3 ? AppColors.peach : AppColors.lavender,
        child: Text('$pos',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pos <= 3 ? AppColors.aubergine : AppColors.lavenderInk)),
      ),
      title: Text((r['name'] ?? '—').toString(),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(
        [
          if ((r['zone'] ?? '').toString().isNotEmpty) r['zone'],
          '${fmtInt(r['people'] as num?)} personas',
          if (overall != null) '★ ${fmtScore(overall)}',
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text(v, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        Icon(Icons.chevron_right_rounded, color: AppColors.muted),
      ]),
    );
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

// ------------------------------------------------------------------------ Datos
class _DataTab extends StatefulWidget {
  final Map<String, dynamic> stats;
  const _DataTab({required this.stats});

  @override
  State<_DataTab> createState() => _DataTabState();
}

class _DataTabState extends State<_DataTab> {
  static String get _base =>
      kEnv == 'prod' ? 'https://duelseat-prod-data.web.app' : 'https://duelseat-dev-data.web.app';

  late final Future<Map<String, dynamic>?> _catalog = _json('$_base/catalog/latest.json');
  late final Future<Map<String, dynamic>?> _sun = _json('$_base/sun/latest.json');
  late final Future<List<Map<String, dynamic>>> _closures = Db.placeStatusAll();

  static Future<Map<String, dynamic>?> _json(String url) async {
    try {
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final gen = widget.stats['generatedAt'] is Timestamp ? (widget.stats['generatedAt'] as Timestamp).toDate() : null;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 40),
          children: [
            PanelCard(
              title: 'Procesos',
              subtitle: 'Se ejecutan en GitHub Actions',
              child: Column(children: [
                _proc('Métricas diarias', gen),
                FutureBuilder(future: _catalog, builder: (_, s) {
                  final b = DateTime.tryParse((s.data?['built'] ?? '').toString());
                  return _proc('Catálogo de restaurantes', b, loading: s.connectionState != ConnectionState.done, staleDays: 45);
                }),
                FutureBuilder(future: _sun, builder: (_, s) {
                  final v = (s.data?['version'] ?? '').toString();
                  return _proc('Terrazas al sol', _versionDate(v),
                      loading: s.connectionState != ConnectionState.done, staleDays: 400, extra: v);
                }),
              ]),
            ),
            _securityCard(_m(widget.stats['security'])),
            FutureBuilder<Map<String, dynamic>?>(
              future: _catalog,
              builder: (context, s) {
                final c = s.data;
                if (c == null) return const SizedBox();
                final countries = _m(c['countries']);
                final rows = countries.entries
                    .map((e) => (_m(e.value)['name']?.toString() ?? e.key, _n(_m(e.value), 'count').toDouble()))
                    .toList()
                  ..sort((x, y) => y.$2.compareTo(x.$2));
                return PanelCard(
                  title: 'Catálogo',
                  subtitle: 'Versión ${c['release'] ?? '—'} · ${(c['attribution'] ?? '').toString().replaceFirst('Datos de lugares: ', '')}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      KpiGrid([
                        KpiTile(label: 'Sitios', value: fmtInt(c['count'] as num?)),
                        KpiTile(label: 'Cuadrículas', value: fmtInt(c['tiles'] as num?)),
                        KpiTile(label: 'Categorías', value: fmtInt((c['cats'] as List?)?.length)),
                        KpiTile(label: 'Países', value: fmtInt(countries.length)),
                      ]),
                      if (rows.length > 1) ...[
                        const SizedBox(height: 12),
                        HBarList([for (final r in rows.take(10)) (r.$1, r.$2, fmtInt(r.$2))]),
                      ],
                    ],
                  ),
                );
              },
            ),
            FutureBuilder<Map<String, dynamic>?>(
              future: _sun,
              builder: (context, s) {
                final c = s.data;
                if (c == null) return const SizedBox();
                final src = _m(c['sources']);
                return PanelCard(
                  title: 'Terrazas al sol',
                  subtitle: 'Versión ${c['version'] ?? '—'}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      KpiGrid([KpiTile(label: 'Terrazas', value: fmtInt(c['count'] as num?))]),
                      if (src.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        HBarList([
                          for (final e in (src.entries.toList()
                            ..sort((x, y) => ((y.value as num?) ?? 0).compareTo((x.value as num?) ?? 0))))
                            (e.key, ((e.value as num?) ?? 0).toDouble(), fmtInt(e.value as num?)),
                        ]),
                      ],
                    ],
                  ),
                );
              },
            ),
            FutureBuilder<List<Map<String, dynamic>>>(
              future: _closures,
              builder: (context, s) {
                final rows = s.data ?? const [];
                return PanelCard(
                  title: 'Avisos de "Ha cerrado"',
                  subtitle: '2 personas: puede que haya cerrado · 3 o más: se oculta',
                  child: s.connectionState != ConnectionState.done
                      ? const LinearProgressIndicator()
                      : rows.isEmpty
                          ? Text('Ningún sitio con avisos.', style: TextStyle(color: AppColors.muted, fontSize: 13))
                          : Column(children: [
                              for (final r in rows)
                                ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text((r['placeId'] ?? r['id']).toString()),
                                  trailing: StatusPill(
                                    r['status'] == 'closed'
                                        ? 'Oculto · ${r['reports']} avisos'
                                        : 'Puede · ${r['reports']} avisos',
                                    level: r['status'] == 'closed' ? 2 : 1,
                                  ),
                                ),
                            ]),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _securityCard(Map<String, dynamic> sec) {
    final alerts = _l(sec['alerts']);
    final orphans = _m(sec['orphans']);
    return PanelCard(
      title: 'Seguridad',
      subtitle: 'Lo revisa el cálculo diario',
      trailing: StatusPill(alerts.isEmpty ? 'Sin alertas' : '${alerts.length} alertas', level: alerts.isEmpty ? 0 : 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KpiGrid([
            KpiTile(label: 'Cuentas sin verificar', value: fmtInt(sec['untrusted'] as num?),
                hint: 'No cuentan en medias ni en el panel hasta verificar'),
            KpiTile(label: 'Cuentas borradas (anónimas)', value: fmtInt(_m(sec['deletions'])['anonymized'] as num?),
                hint: 'Notas guardadas sin identificar a nadie'),
            KpiTile(label: 'Restos de cuentas borradas', value: fmtInt(orphans.values.whereType<num>().fold<num>(0, (a, b) => a + b)),
                hint: 'Limpieza: ${sec['cleanup'] ?? '—'}'),
          ]),
          for (final a in alerts)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFD0505C)),
              title: Text(switch (a['kind']) {
                'eventos' => 'Una cuenta envió ${a['n']} eventos el ${a['day']}',
                'sitios' => 'Una cuenta tiene ${a['n']} sitios guardados',
                'altas' => '${a['n']} altas en 24 horas',
                'nuevas' => '${a['n']} cuentas nuevas han puntuado ${a['name'] ?? a['osmId']}: revisar',
                'web' => '${a['n']} eventos de la web en 24 horas: posible abuso',
                'formulario' => '${a['n']} restaurantes enviados en 24 horas: revisar si es spam',
                'preregistro' => '${a['n']} preregistros en 24 horas: revisar si es spam',
                'alias' => '${a['n']} perfiles comparten alias: tendrán que elegir otro al editar el perfil',
                _ => a.toString(),
              }),
              subtitle: a['uid'] == null ? null : Text('uid ${a['uid']}'),
            ),
          if (orphans.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                orphans.entries.map((e) => '${e.key}: ${e.value}').join(' · '),
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
        ],
      ),
    );
  }

  /// Versiones del sol tipo "2026-12-20.1" o "20261220…".
  DateTime? _versionDate(String v) {
    final m = RegExp(r'(\d{4})-?(\d{2})-?(\d{2})').firstMatch(v);
    if (m == null) return null;
    return DateTime.tryParse('${m[1]}-${m[2]}-${m[3]}');
  }

  Widget _proc(String name, DateTime? when, {bool loading = false, int staleDays = 2, String? extra}) {
    final age = when == null ? null : DateTime.now().difference(when).inDays;
    final level = when == null ? 2 : (age! <= staleDays ? 0 : 1);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: extra == null || extra.isEmpty ? null : Text(extra),
      trailing: loading
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : StatusPill(
              when == null ? 'Sin datos' : (age == 0 ? 'Hoy' : 'Hace $age ${age == 1 ? 'día' : 'días'}'),
              level: level,
            ),
    );
  }
}

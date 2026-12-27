import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../logic/recommend.dart' show distanceKm, fmtKm;
import '../logic/sun.dart';
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/location_service.dart';
import '../services/metrics.dart';
import '../services/sun_service.dart';
import '../theme.dart';
import '../widgets/place_picker.dart';
import 'explore_screen.dart' show showPlaceSheet;
import 'my_restaurant_actions.dart' show addPlaceWantToGo;
import '../l10n/i18n.dart';

const _madridCentro = LatLng(40.4168, -3.7038);
const _sunColor = Color(0xFFFFC34D);

/// Barra del día (de 7 a 22 h) con los tramos de sol y una marca en la hora elegida.
class SunBar extends StatelessWidget {
  final List<(DateTime, DateTime)> intervals;
  final DateTime at;
  final bool showHours;
  const SunBar(this.intervals, this.at, {super.key, this.showHours = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: showHours ? 34 : 10,
        width: double.infinity,
        child: CustomPaint(painter: _SunBarPainter(intervals, at, showHours)),
      );
}

class _SunBarPainter extends CustomPainter {
  final List<(DateTime, DateTime)> intervals;
  final DateTime at;
  final bool showHours;
  _SunBarPainter(this.intervals, this.at, this.showHours);

  static const _from = 7.0, _to = 22.0;

  double _x(DateTime t, double w) {
    final h = t.hour + t.minute / 60;
    return ((h - _from) / (_to - _from)).clamp(0.0, 1.0) * w;
  }

  @override
  void paint(Canvas canvas, Size size) {
    const barH = 10.0;
    final r = RRect.fromLTRBR(0, 0, size.width, barH, const Radius.circular(5));
    canvas.drawRRect(r, Paint()..color = AppColors.lavender);
    canvas.save();
    canvas.clipRRect(r);
    for (final (a, b) in intervals) {
      canvas.drawRect(Rect.fromLTRB(_x(a, size.width), 0, _x(b, size.width), barH),
          Paint()..color = _sunColor);
    }
    canvas.restore();
    final x = _x(at, size.width);
    canvas.drawRect(Rect.fromLTWH(x - 1.5, -2, 3, barH + 4), Paint()..color = AppColors.aubergine);
    if (showHours) {
      final tp = TextPainter(textDirection: TextDirection.ltr);
      for (final h in [8, 11, 14, 17, 20]) {
        final hx = (h - _from) / (_to - _from) * size.width;
        tp.text = TextSpan(text: trf('{0} h', [h]), style: TextStyle(fontSize: 10, color: AppColors.muted));
        tp.layout();
        tp.paint(canvas, Offset((hx - tp.width / 2).clamp(0, size.width - tp.width), barH + 6));
      }
    }
  }

  @override
  bool shouldRepaint(_SunBarPainter old) => old.at != at || old.intervals != intervals;
}

class _Row {
  final Terrace t;
  final double km;
  final List<(DateTime, DateTime)> intervals;
  final String label;
  final bool sunny;
  final int left;
  _Row(this.t, this.km, this.intervals, this.label, this.sunny, this.left);
}

/// Terrazas al sol: cuáles tienen sol a la hora que elijas y hasta cuándo.
class TerracesScreen extends StatefulWidget {
  final LatLng? here;
  final String? label;
  const TerracesScreen({super.key, this.here, this.label});

  @override
  State<TerracesScreen> createState() => _TerracesScreenState();
}

class _TerracesScreenState extends State<TerracesScreen> {
  late LatLng _center = widget.here ?? _madridCentro;
  late bool _usingCentre = widget.here == null;
  late String _label = widget.here == null ? 'Centro de Madrid' : (widget.label ?? 'Cerca de ti');

  Future<void> _changePlace() async {
    final p = await pickPlace(context, title: '¿Dónde buscas terraza?');
    if (p == null || !mounted) return;
    setState(() {
      _center = p.at;
      _label = p.label;
      _usingCentre = false;
      _data = SunService.around(_center.lat, _center.lng);
    });
  }
  late Future<List<Terrace>?> _data = SunService.around(_center.lat, _center.lng);
  int _dayOffset = 0;
  late double _minutes = _nowMinutes();
  bool _onlySun = true;
  bool _usedNow = true;

  /// Busco sol (invierno) o sombra (verano). Por defecto según la época del año.
  bool _shade = DateTime.now().month >= 5 && DateTime.now().month <= 9;

  static double _nowMinutes() {
    final n = DateTime.now();
    return ((n.hour * 60 + n.minute) / 15).round() * 15.0;
  }

  DateTime get _day {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + _dayOffset);
  }

  DateTime get _at => DateTime(_day.year, _day.month, _day.day, _minutes ~/ 60, (_minutes % 60).toInt());

  void _useCentre() => setState(() {
        _center = _madridCentro;
        _usingCentre = true;
        _label = 'Centro de Madrid';
        _data = SunService.around(_center.lat, _center.lng);
      });

  @override
  void initState() {
    super.initState();
    Metrics.log(Ev.recoAction, {'a': 'terraces'});
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Terrazas al sol'))),
      body: FutureBuilder<List<Terrace>?>(
        future: _data,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.data == null) {
            return Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(tr('No se pudieron cargar las terrazas. Revisa la conexión.')),
              ),
            );
          }
          final at = _at;
          final rows = <_Row>[];
          for (final t in snap.data!) {
            if (t.unconfirmed) continue; // solo sitios con terraza
            final km = distanceKm(_center.lat, _center.lng, t.lat, t.lng);
            if (km > 1.5) continue;
            // Los árboles solo se informan: su sombra cambia con la estación y con la poda,
            // y meterlos en el cálculo restaba precisión.
            final iv = t.intervals(_day);
            var (label, sunny) = sunSummary(iv, at);
            if (_shade) {
              if (!sunny) {
                DateTime? next;
                for (final e in iv) {
                  if (e.$1.isAfter(at)) {
                    next = e.$1;
                    break;
                  }
                }
                label = next == null ? 'Sombra el resto del día' : 'Sombra hasta las ${hhmm(next)}';
              } else if (t.hasShade) {
                label = 'Sol, pero con ${t.equipment.contains('T') ? 'toldo' : t.equipment.contains('C') ? 'cerramiento' : 'sombrillas'}';
              }
              if (_onlySun && sunny && !t.hasShade) continue;
            } else if (_onlySun && !sunny) {
              continue;
            }
            rows.add(_Row(t, km, iv, label, sunny, sunMinutesLeft(iv, at)));
          }
          rows.sort((a, b) {
            if (_shade) {
              final sa = !a.sunny ? 0 : (a.t.hasShade ? 1 : 2);
              final sb = !b.sunny ? 0 : (b.t.hasShade ? 1 : 2);
              if (sa != sb) return sa - sb;
              return a.km.compareTo(b.km);
            }
            if (a.sunny != b.sunny) return a.sunny ? -1 : 1;
            final byLeft = b.left.compareTo(a.left);
            return byLeft != 0 ? byLeft : a.km.compareTo(b.km);
          });
          final (_, sunEl) = sunPosition(at, _center.lat, _center.lng);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: ActionChip(
                  avatar: const Icon(Icons.place_rounded, size: 18),
                  label: Text(trf('{0} · cambiar', [_label])),
                  onPressed: _changePlace,
                ),
              ),
              if (snap.data!.isEmpty || _usingCentre)
                Card(
                  color: AppColors.peachSoft,
                  child: ListTile(
                    leading: const Icon(Icons.location_city_rounded),
                    title: Text(_usingCentre
                        ? tr('Mostrando el centro de Madrid')
                        : tr('No tenemos terrazas con datos cerca de aquí')),
                    subtitle: Text(_usingCentre
                        ? tr('Pulsa "cambiar" para elegir tu ubicación u otro lugar.')
                        : tr('Aún no hay terrazas registradas en esta zona (o es País Vasco o '
                            'Navarra, sin datos de edificios). Pulsa para ver el centro de Madrid.')),
                    onTap: _usingCentre ? null : _useCentre,
                  ),
                ),
              Row(
                children: [
                  for (final (d, label) in [(0, 'Hoy'), (1, 'Mañana'), (2, 'Pasado')])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(label),
                        selected: _dayOffset == d,
                        onSelected: (_) => setState(() => _dayOffset = d),
                      ),
                    ),
                  const Spacer(),
                  if (!_usedNow || _dayOffset != 0)
                    TextButton(
                      onPressed: () => setState(() {
                        _dayOffset = 0;
                        _minutes = _nowMinutes();
                        _usedNow = true;
                      }),
                      child: Text(tr('Ahora')),
                    ),
                ],
              ),
              Row(
                children: [
                  const Icon(Icons.schedule_rounded, size: 20),
                  const SizedBox(width: 6),
                  Text(hhmm(at), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  Expanded(
                    child: Slider(
                      min: 7 * 60,
                      max: 22 * 60,
                      divisions: 60,
                      value: _minutes.clamp(7 * 60, 22 * 60).toDouble(),
                      onChanged: (v) => setState(() {
                        _minutes = v;
                        _usedNow = false;
                      }),
                    ),
                  ),
                ],
              ),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(tr('Busco sol')), icon: Text('☀️')),
                  ButtonSegment(value: true, label: Text(tr('Busco sombra')), icon: Text('🌳')),
                ],
                selected: {_shade},
                onSelectionChanged: (v) => setState(() => _shade = v.first),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_shade ? tr('Solo con sombra (o sombrillas/toldo)') : tr('Solo las que tienen sol')),
                value: _onlySun,
                onChanged: (v) => setState(() => _onlySun = v),
              ),
              if (sunEl <= 0)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.nightlight_round),
                    title: Text(tr('A esa hora ya no hay sol')),
                    subtitle: Text(tr('Mueve la hora o mira mañana.')),
                  ),
                ),
              Text(
                '${rows.length} terraza${rows.length == 1 ? '' : 's'} a menos de 1,5 km',
                style: TextStyle(color: outline),
              ),
              const SizedBox(height: 6),
              for (final r in rows.take(80)) _TerraceCard(r, at),
              const SizedBox(height: 12),
              Text(
                trf('Cálculo aproximado con la altura de los edificios. Las sombrillas, toldos y estufas salen del censo municipal. Los árboles (de OpenStreetMap) solo se indican, no entran en el cálculo.\n{0}', [SunService.attribution]),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: outline),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TerraceCard extends StatelessWidget {
  final _Row r;
  final DateTime at;
  const _TerraceCard(this.r, this.at);

  @override
  Widget build(BuildContext context) {
    final t = r.t;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => openTerracePlace(context, t, at),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(r.sunny ? '☀️' : '⛅', style: const TextStyle(fontSize: 22)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(t.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                        Text([r.label, 'a ${fmtKm(r.km)}', if (t.tables > 0) '${t.tables} mesas', ...t.equipmentLabels].join(' · '),
                            style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: r.sunny ? const Color(0xFF8A5A00) : null)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SunBar(r.intervals, at),
            ],
          ),
        ),
      ),
    );
  }
}

/// Al tocar una terraza se abre la ficha del restaurante (con su sol). Si no está en el
/// catálogo, la ficha de la terraza.
Future<void> openTerracePlace(BuildContext context, Terrace t, DateTime at) async {
  if (t.placeId.isNotEmpty) {
    final p = await CatalogService.byId(t.placeId, t.lat, t.lng);
    if (!context.mounted) return;
    if (p != null) return showPlaceSheet(context, p, terrace: t, at: at);
  }
  showTerraceSheet(context, t, at);
}

/// Ficha de una terraza: tramos de sol del día, datos y acciones.
void showTerraceSheet(BuildContext context, Terrace t, DateTime at) {
  final day = DateTime(at.year, at.month, at.day);
  final iv = t.intervals(day);
  final (label, _) = sunSummary(iv, at);
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(t.displayName,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
            Text([t.address, if (t.location.isNotEmpty) t.location].join(' · ')),
            const SizedBox(height: 12),
            Text('$label (${hhmm(at)})', style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SunBar(iv, at, showHours: true),
            const SizedBox(height: 4),
            Text(
              iv.isEmpty
                  ? tr('Ese día no le da el sol directo.')
                  : 'Sol: ${iv.map((e) => '${hhmm(e.$1)}–${hhmm(e.$2)}').join(', ')}',
            ),
            if (t.isCorner)
              for (final s in [0, 1])
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Fachada ${s + 1}: ${() {
                      final si = t.sideIntervals(s, day);
                      return si.isEmpty ? 'sin sol' : si.map((e) => '${hhmm(e.$1)}–${hhmm(e.$2)}').join(', ');
                    }()}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (t.tables > 0) Chip(label: Text(trf('{0} mesas', [t.tables]))),
                for (final e in t.equipmentLabels) Chip(label: Text(e)),
                if (t.season.isNotEmpty) Chip(label: Text(t.season)),
                if (t.closeWeek.isNotEmpty)
                  Chip(label: Text(trf('Cierra {0} (fin de semana {1})', [t.closeWeek, t.closeWeekend]))),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${t.lat},${t.lng}'),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.directions_walk_rounded),
                    label: Text(tr('Cómo llegar')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      Metrics.log(Ev.recoAction, {'a': 'terrace_save'});
                      // Si ya lo tienes, avisa en vez de duplicarlo.
                      await addPlaceWantToGo(
                        context,
                        RestaurantDraft(
                          name: t.displayName,
                          address: t.address,
                          lat: t.lat,
                          lng: t.lng,
                          osmId: t.placeId,
                        ),
                      );
                    },
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(tr('Quiero ir')),
                  ),
                ),
              ],
            ),
            if (t.placeId.isNotEmpty)
              TextButton.icon(
                onPressed: () async {
                  final p = await CatalogService.byId(t.placeId, t.lat, t.lng);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  if (p != null && context.mounted) showPlaceSheet(context, p, terrace: t);
                },
                icon: const Icon(Icons.storefront_outlined),
                label: Text(tr('Ver ficha del restaurante')),
              ),
            const SizedBox(height: 8),
            Text(
              'Aproximado: usa la altura de los edificios del Catastro y la posición del sol. '
              '${t.hasTrees ? 'Hay árboles cerca: pueden dar más sombra de la que se ve aquí (no entran en el cálculo). ' : ''}'
              '${t.isCorner ? 'Hace esquina: calculamos las dos fachadas porque no sabemos en cuál está la terraza.' : ''}',
              style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.outline),
            ),
          ],
        ),
      ),
    ),
  );
}

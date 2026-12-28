import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/recommend.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../services/location_service.dart';
import '../services/metrics.dart';
import '../services/places_service.dart';
import '../services/sun_service.dart';
import '../logic/sun.dart';
import 'terraces_screen.dart';
import 'reservations_screen.dart' show addReservation;
import 'my_restaurant_actions.dart';
import '../widgets/terrace_info.dart';
import '../widgets/closure_info.dart';
import '../widgets/suggest_edit.dart';
import '../theme.dart';
import '../widgets/place_picker.dart';
import '../widgets/common.dart';
import '../widgets/restaurant_contact.dart';
import '../services/awards.dart';
import '../widgets/award_chips.dart';
import '../widgets/community_score.dart';
import '../l10n/i18n.dart';

/// Datos que necesitan las recomendaciones: tu perfil, tus sitios y los ocultos.
class _TasteData {
  final UserProfile? profile;
  final List<Restaurant> mine;
  final Set<String> hidden;
  const _TasteData(this.profile, this.mine, this.hidden);
}

/// Escucha perfil, sitios guardados y ocultos, y reconstruye al cambiar.
mixin _TasteListener<T extends StatefulWidget> on State<T> {
  _TasteData? taste;
  UserProfile? _profile;
  List<Restaurant>? _mine;
  Set<String> _hidden = {};
  Set<String> _closed = {};
  final _subs = <StreamSubscription>[];

  void _emit() {
    if (!mounted || _mine == null) return;
    setState(() => taste = _TasteData(_profile, _mine!, {..._hidden, ..._closed}));
  }

  @override
  void initState() {
    super.initState();
    Db.closedPlaces().then((c) {
      _closed = c;
      _emit();
    });
    _subs
      ..add(Db.profileStream(Db.uid).listen((p) {
        _profile = p;
        _emit();
      }, onError: (_) {}))
      ..add(Db.myRestaurantsStream().listen((m) {
        _mine = m;
        _emit();
      }, onError: (_) {}))
      ..add(Db.hiddenPlacesStream().listen((h) {
        _hidden = h;
        _emit();
      }, onError: (_) {}));
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

Restaurant _asRestaurant(PlaceResult p) => Restaurant(
      id: '',
      name: p.name,
      zone: p.zone,
      cuisine: p.cuisine,
      address: p.address,
      lat: p.lat,
      lng: p.lng,
      phone: p.phone,
      website: p.website,
      osmId: p.osmId,
    );

Future<void> _hide(BuildContext context, PlaceResult p) async {
  await Db.hidePlace(p.osmId);
  Metrics.log(Ev.recoAction, {'a': 'hide', 'cuisine': p.cuisine, 'osmId': p.osmId});
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(tr('No te lo volveremos a recomendar.')),
      action: SnackBarAction(label: tr('Deshacer'), onPressed: () => Db.unhidePlace(p.osmId)),
    ));
}

void _openSheet(BuildContext context, Recommendation rec, [Terrace? terrace]) {
  Metrics.log(Ev.recoAction, {'a': 'open', 'cuisine': rec.place.cuisine, 'osmId': rec.place.osmId});
  showPlaceSheet(context, rec.place, km: rec.km, reason: rec.reason, terrace: terrace, fromReco: true);
}

/// Ficha de un sitio del catálogo (Explorar, buscador de Inicio, Terrazas): datos,
/// terraza, Media DuelsEat y botones para guardarlo. Si ya lo tienes, lleva a tu ficha.
Future<void> showPlaceSheet(BuildContext context, PlaceResult p,
    {double? km, String reason = '', Terrace? terrace, bool fromReco = false, DateTime? at}) async {
  // Correcciones aprobadas ("Sugerir un cambio") por encima de los datos del catálogo.
  final fix = await Db.placeFix(p.osmId);
  if (fix != null) {
    String f(String k, String v) => (fix[k] ?? '').toString().isNotEmpty ? fix[k].toString() : v;
    p = PlaceResult(
      osmId: p.osmId, name: f('name', p.name), address: f('address', p.address), zone: p.zone,
      cuisine: f('cuisine', p.cuisine), phone: f('phone', p.phone), website: f('website', p.website),
      email: p.email, lat: p.lat, lng: p.lng, kind: p.kind, country: p.country,
    );
  }
  if (!context.mounted) return;
  final draft = RestaurantDraft.fromPlace(p);
  if (p.osmId.isNotEmpty) {
    Metrics.log(Ev.placeView, {'osmId': p.osmId, 'src': fromReco ? 'reco' : (terrace != null ? 'terrace' : 'search')});
  }
  final mine = await Db.findMine(draft);
  if (!context.mounted) return;
  if (mine != null) return showMyRestaurantSheet(context, mine);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(p.name,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
              subtitle: Text([
                [if (p.cuisine.isNotEmpty) tr(p.cuisine), if (km != null) fmtKm(km)].join(' · '),
                if (p.address.isNotEmpty) p.address,
                if (reason.isNotEmpty) reason,
              ].where((t) => t.isNotEmpty).join('\n')),
            ),
            AwardChips(p.osmId),
            CommunityScore(p.osmId),
            if (terrace == null)
              TerraceInfo(placeId: p.osmId, name: p.name, lat: p.lat, lng: p.lng),
            if (terrace != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(trf('☀️ Terraza · {0}', [sunSummary(terrace.intervals(at ?? DateTime.now()), at ?? DateTime.now()).$1]),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    SunBar(terrace.intervals(at ?? DateTime.now()), at ?? DateTime.now(), showHours: true),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          showTerraceSheet(context, terrace, at ?? DateTime.now());
                        },
                        icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                        label: Text(terrace.isCorner
                            ? tr('Detalle del sol (hace esquina: dos fachadas)')
                            : tr('Detalle del sol, mesas y horario')),
                      ),
                    ),
                  ],
                ),
              ),
            RestaurantContact(_asRestaurant(p), source: 'explore'),
            ClosureInfo(placeId: p.osmId, name: p.name),
            Center(
              child: SuggestEditButton(
                placeId: p.osmId, name: p.name, cuisine: p.cuisine, address: p.address,
                phone: p.phone, website: p.website,
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        addPlaceAsVisited(context, draft);
                      },
                      icon: const Icon(Icons.check_circle_outline_rounded),
                      label: Text(tr('He ido')),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Metrics.log(Ev.recoAction, {'a': 'save', 'cuisine': p.cuisine, 'osmId': p.osmId});
                        addPlaceWantToGo(context, draft);
                      },
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: Text(tr('Quiero ir')),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      addReservation(context, place: draft);
                    },
                    icon: const Icon(Icons.event_available_rounded, size: 18),
                    label: Text(tr('Tengo reserva')),
                  ),
                  if (fromReco)
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _hide(context, p);
                      },
                      child: Text(tr('No me interesa')),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(trf('Datos: {0}', [CatalogService.attribution]),
                  style: TextStyle(fontSize: 11, color: Theme.of(ctx).colorScheme.outline)),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Tus "Quiero ir" con ubicación a menos de [maxKm], del más cercano al más lejano.
List<(Restaurant, double)> wantNear(List<Restaurant> mine, double lat, double lng, double maxKm) {
  final out = <(Restaurant, double)>[];
  for (final r in mine) {
    if (!r.wantToGo || !r.hasLocation) continue;
    final km = distanceKm(lat, lng, r.lat!, r.lng!);
    if (km <= maxKm) out.add((r, km));
  }
  out.sort((a, b) => a.$2.compareTo(b.$2));
  return out;
}

class _WantCard extends StatelessWidget {
  final Restaurant r;
  final double km;
  final Terrace? terrace;
  const _WantCard(this.r, this.km, {this.terrace});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Card(
      color: AppColors.mintSoft,
      child: ListTile(
        leading: Icon(Icons.bookmark_rounded, color: AppColors.mintInk),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text([
          [if (r.cuisine.isNotEmpty) tr(r.cuisine), fmtKm(km)].join(' · '),
          if (terrace != null) '☀️ Terraza · ${sunSummary(terrace!.intervals(now), now).$1}',
          'Quiero ir · cerca de ti',
        ].join('\n')),
        isThreeLine: terrace != null,
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => showMyRestaurantSheet(context, r),
      ),
    );
  }
}

class _RecoCard extends StatelessWidget {
  final Recommendation rec;
  final Terrace? terrace;
  const _RecoCard(this.rec, {this.terrace});

  @override
  Widget build(BuildContext context) {
    final p = rec.place;
    final icon = switch (p.kind) {
      'bar' => Icons.local_bar_rounded,
      'cafe' => Icons.local_cafe_rounded,
      _ => Icons.restaurant_rounded,
    };
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openSheet(context, rec, terrace),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.peachSoft,
                foregroundColor: AppColors.peachInk,
                child: Icon(icon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text([if (p.cuisine.isNotEmpty) tr(p.cuisine), fmtKm(rec.km)].join(' · ')),
                    if (terrace != null)
                      Text(
                        trf('☀️ Terraza · {0}', [sunSummary(terrace!.intervals(DateTime.now()), DateTime.now()).$1]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Color(0xFF8A5A00), fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    Text(rec.reason,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: AppColors.aubergineSoft, fontSize: 13, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('Quiero ir'),
                icon: const Icon(Icons.bookmark_add_outlined),
                onPressed: () => addPlaceWantToGo(context, RestaurantDraft.fromPlace(p)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Inicio: un único "Cerca de ti" que mezcla tus Quiero ir, sitios de tus listas y
/// recomendaciones. Un icono dice qué es cada uno: 💚 Quiero ir, 📋 de una lista, ✨ para ti.
class NearYouSection extends StatefulWidget {
  final LatLng? here;
  final VoidCallback onLocate;
  final bool locating;
  final Future<List<PendingPlace>>? shared;
  final void Function(PendingPlace p)? onOpenShared;
  const NearYouSection({
    super.key,
    required this.here,
    required this.onLocate,
    this.locating = false,
    this.shared,
    this.onOpenShared,
  });

  @override
  State<NearYouSection> createState() => _NearYouSectionState();
}

class _NearYouSectionState extends State<NearYouSection> with _TasteListener {
  Future<List<PlaceResult>?>? _candidates;
  LatLng? _for;
  Map<String, Terrace> _sunMap = const {};

  void _load() {
    final h = widget.here;
    if (h == null || identical(h, _for)) return;
    _for = h;
    _candidates = CatalogService.around(h.lat, h.lng);
    SunService.around(h.lat, h.lng).then((l) {
      if (mounted && l != null) setState(() => _sunMap = SunService.byPlace(l));
    });
  }

  @override
  Widget build(BuildContext context) {
    _load();
    final here = widget.here;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          tr('Cerca de ti'),
          trailing: here == null
              ? null
              : TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ExploreScreen(here: here)),
                  ),
                  child: Text(tr('Explorar')),
                ),
        ),
        if (here == null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.near_me_outlined),
              title: Text(tr('¿Qué tienes cerca?'), style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(tr('Activa la ubicación: tus Quiero ir cercanos y recomendaciones a tu gusto.')),
              trailing: widget.locating
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.chevron_right_rounded),
              onTap: widget.locating ? null : widget.onLocate,
            ),
          )
        else
          FutureBuilder<List<PendingPlace>>(
            future: widget.shared,
            builder: (context, sh) => FutureBuilder<List<PlaceResult>?>(
              future: _candidates,
              builder: (context, cand) {
                if (cand.connectionState != ConnectionState.done || taste == null) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final t = taste!;
                final wants = wantNear(t.mine, here.lat, here.lng, 3).take(3).toList();
                final seen = {for (final (r, _) in wants) if (r.osmId.isNotEmpty) r.osmId};
                final fromLists = <(PendingPlace, double)>[
                  for (final p in sh.data ?? const <PendingPlace>[])
                    if (p.restaurant.hasLocation && !seen.contains(p.restaurant.osmId))
                      (p, distanceKm(here.lat, here.lng, p.restaurant.lat!, p.restaurant.lng!)),
                ]..sort((a, b) => a.$2.compareTo(b.$2));
                final recos = recommend(
                  candidates: cand.data ?? const [],
                  lat: here.lat,
                  lng: here.lng,
                  taste: buildTaste(t.profile?.cuisines ?? const [], t.mine),
                  mine: t.mine,
                  hidden: t.hidden,
                  maxKm: 1.5,
                  limit: 3,
                );
                final tiles = <Widget>[
                  for (final (r, km) in wants)
                    _NearCard(
                      badge: '💚',
                      kind: tr('Quiero ir'),
                      name: r.name,
                      detail: [if (r.cuisine.isNotEmpty) tr(r.cuisine), fmtKm(km)].join(' · '),
                      terrace: _sunMap[r.osmId],
                      tone: AppColors.mintSoft,
                      onTap: () => showMyRestaurantSheet(context, r),
                    ),
                  for (final (p, km) in fromLists.where((e) => e.$2 <= 3).take(2))
                    _NearCard(
                      badge: '📋',
                      kind: trf('Lista {0}', [p.list?.name ?? '']),
                      name: p.restaurant.name,
                      detail: [if (p.restaurant.cuisine.isNotEmpty) tr(p.restaurant.cuisine), fmtKm(km)].join(' · '),
                      terrace: _sunMap[p.restaurant.osmId],
                      tone: AppColors.lavender,
                      onTap: () => widget.onOpenShared?.call(p),
                    ),
                  for (final r in recos)
                    _NearCard(
                      badge: '✨',
                      kind: r.reason.isEmpty ? tr('Para ti') : r.reason,
                      name: r.place.name,
                      detail: [if (r.place.cuisine.isNotEmpty) tr(r.place.cuisine), fmtKm(r.km)].join(' · '),
                      terrace: _sunMap[r.place.osmId],
                      tone: AppColors.peachSoft,
                      onTap: () => _openSheet(context, r, _sunMap[r.place.osmId]),
                    ),
                ];
                if (tiles.isEmpty) {
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.explore_off_outlined),
                      title: Text(tr('Aún no tenemos nada por aquí')),
                      subtitle: Text(tr('Guarda sitios en "Quiero ir" o abre Explorar.')),
                    ),
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...tiles.take(6),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
                      child: Text(tr('💚 tus Quiero ir · 📋 de tus listas · ✨ recomendado para ti'),
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ),
                  ],
                );
              },
            ),
          ),
      ],
    );
  }
}

class _NearCard extends StatelessWidget {
  final String badge;
  final String kind;
  final String name;
  final String detail;
  final Terrace? terrace;
  final Color tone;
  final VoidCallback onTap;
  const _NearCard({
    required this.badge,
    required this.kind,
    required this.name,
    required this.detail,
    required this.tone,
    required this.onTap,
    this.terrace,
  });

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tone, borderRadius: BorderRadius.circular(14)),
                child: Text(badge, style: const TextStyle(fontSize: 22)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                    Text(detail, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    if (terrace != null)
                      Text(trf('☀️ Terraza · {0}', [sunSummary(terrace!.intervals(now), now).$1]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.peachInk)),
                    Text(kind, maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.aubergineSoft)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// Explorar: recomendaciones con filtros de cocina, tipo y distancia.
class ExploreScreen extends StatefulWidget {
  final LatLng here;
  final String label;
  const ExploreScreen({super.key, required this.here, this.label = 'Cerca de ti'});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> with _TasteListener {
  late LatLng _center = widget.here;
  late String _label = widget.label;
  int _rings = 1;
  late Future<List<PlaceResult>?> _candidates = _loadCandidates();
  String? _cuisine;
  String? _kind;
  bool _sunOnly = false;
  Map<String, Terrace> _sunMap = const {};

  /// Distinción de guía: null (todas), 'm' (Michelin) o 'r' (Repsol), y nivel exacto
  /// (estrellas o soles; null = cualquiera).
  String? _award;
  int? _awardLevel;

  void _loadSun() {
    SunService.around(_center.lat, _center.lng, rings: _rings).then((l) {
      if (mounted && l != null) setState(() => _sunMap = SunService.byPlace(l));
    });
  }

  @override
  void initState() {
    super.initState();
    _loadSun();
    Awards.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  /// _rings: 1 = 1,5 km, 2 = 3 km, 0 = sin límite (toda España, solo sitios de las guías).
  Future<List<PlaceResult>?> _loadCandidates() async {
    if (_rings == 0) {
      await Awards.load();
      return Awards.places();
    }
    return CatalogService.around(_center.lat, _center.lng, rings: _rings);
  }

  double get _maxKm => _rings == 0 ? 5000 : (_rings == 1 ? 1.5 : 3);

  Future<void> _changePlace() async {
    final p = await pickPlace(context, title: '¿Dónde quieres explorar?');
    if (p == null || !mounted) return;
    setState(() {
      _center = p.at;
      _label = p.label;
      _sunMap = const {};
      _candidates = _loadCandidates();
    });
    _loadSun();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Explorar')),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => TerracesScreen(here: _center, label: _label)),
            ),
            icon: const Text('☀️'),
            label: Text(tr('Terrazas')),
          ),
        ],
      ),
      body: FutureBuilder<List<PlaceResult>?>(
        future: _candidates,
        builder: (context, cand) => Builder(
          builder: (context) {
            if (cand.connectionState != ConnectionState.done || taste == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (cand.data == null) {
              return Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr('No se pudo cargar el catálogo. Revisa la conexión.')),
                ),
              );
            }
            final t = taste!;
            final tasteModel = buildTaste(t.profile?.cuisines ?? const [], t.mine);
            final base = cand.data!;
            // Cocinas disponibles aquí, de más a menos sitios.
            final counts = <String, int>{};
            for (final p in base) {
              if (p.cuisine.isNotEmpty) counts[p.cuisine] = (counts[p.cuisine] ?? 0) + 1;
            }
            final liked = {for (final c in t.profile?.cuisines ?? const <String>[]) cuisineKey(c)};
            final cuisines = counts.keys.toList()
              ..sort((a, b) {
                final la = liked.contains(cuisineKey(a)) ? 0 : 1;
                final lb = liked.contains(cuisineKey(b)) ? 0 : 1;
                return la != lb ? la - lb : counts[b]! - counts[a]!;
              });
            final now = DateTime.now();
            final list = recommend(
              candidates: [
                for (final p in base)
                  if ((!_sunOnly || (_sunMap[p.osmId]?.sunnyAt(now) ?? false)) &&
                      (_award == null || Awards.has(p.osmId, guide: _award, level: _awardLevel)))
                    p,
              ],
              lat: _center.lat,
              lng: _center.lng,
              taste: tasteModel,
              mine: t.mine,
              hidden: t.hidden,
              cuisine: _cuisine,
              kind: _kind,
              maxKm: _maxKm,
              limit: 60,
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                // Filtros ordenados: dónde, a qué distancia, qué tipo de sitio, qué cocina y sol.
                Card(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _FilterRow(
                          icon: Icons.place_rounded,
                          label: tr('Dónde'),
                          child: InkWell(
                            onTap: _changePlace,
                            child: Text(trf('{0} · cambiar', [_label]),
                                style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.aubergineSoft)),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _FilterRow(
                          icon: Icons.straighten_rounded,
                          label: tr('Distancia'),
                          child: SegmentedButton<int>(
                            showSelectedIcon: false,
                            style: const ButtonStyle(visualDensity: VisualDensity.compact),
                            segments: [
                              ButtonSegment(value: 1, label: Text(tr('1,5 km'))),
                              ButtonSegment(value: 2, label: Text(tr('3 km'))),
                              ButtonSegment(value: 0, label: Text(tr('Sin límite'))),
                            ],
                            selected: {_rings},
                            onSelectionChanged: (v) => setState(() {
                              _rings = v.first;
                              _candidates = _loadCandidates();
                              _loadSun();
                            }),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _FilterRow(
                          icon: Icons.storefront_outlined,
                          label: tr('Tipo'),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (final (k, label) in [
                                  (null, 'Todo'),
                                  ('restaurant', 'Restaurantes'),
                                  ('bar', 'Bares'),
                                  ('cafe', 'Cafeterías'),
                                ])
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(tr(label)),
                                      selected: _kind == k,
                                      onSelected: (_) => setState(() => _kind = k),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _FilterRow(
                          icon: Icons.restaurant_menu_rounded,
                          label: tr('Cocina'),
                          child: InkWell(
                            onTap: () async {
                              final c = await showModalBottomSheet<String>(
                                context: context,
                                showDragHandle: true,
                                isScrollControlled: true,
                                builder: (ctx) => SafeArea(
                                  child: ListView(
                                    shrinkWrap: true,
                                    children: [
                                      ListTile(
                                        leading: const Icon(Icons.auto_awesome_rounded),
                                        title: Text(tr('Para ti (según tus gustos)')),
                                        trailing: _cuisine == null ? const Icon(Icons.check_rounded) : null,
                                        onTap: () => Navigator.pop(ctx, ''),
                                      ),
                                      for (final c in cuisines)
                                        ListTile(
                                          title: Text(tr(c)),
                                          subtitle: liked.contains(cuisineKey(c)) ? Text(tr('De tus favoritas')) : null,
                                          trailing: Text('${counts[c]}', style: TextStyle(color: AppColors.muted)),
                                          selected: _cuisine == c,
                                          onTap: () => Navigator.pop(ctx, c),
                                        ),
                                    ],
                                  ),
                                ),
                              );
                              if (c == null) return;
                              setState(() => _cuisine = c.isEmpty ? null : c);
                            },
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(_cuisine == null ? tr('✨ Para ti') : tr(_cuisine!),
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.aubergineSoft)),
                                ),
                                Icon(Icons.arrow_drop_down_rounded, color: AppColors.aubergineSoft),
                              ],
                            ),
                          ),
                        ),
                        if (_rings == 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 26, top: 4),
                            child: Text(tr('Sin límite: toda España, solo con los sitios de las guías (Michelin y Repsol), del más cercano al más lejano.'),
                                style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                          ),
                        if (_rings == 0 || base.any((p) => Awards.has(p.osmId))) ...[
                          const SizedBox(height: 10),
                          _FilterRow(
                            icon: Icons.workspace_premium_outlined,
                            label: tr('Guías'),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final (k, l) in [(null, tr('Todas')), ('m', '⭐ MICHELIN'), ('r', '☀️ Repsol')])
                                  ChoiceChip(
                                    label: Text(l),
                                    selected: _award == k,
                                    onSelected: (_) => setState(() {
                                      _award = k;
                                      _awardLevel = null;
                                    }),
                                  ),
                                if (_award != null)
                                  for (final n in [1, 2, 3])
                                    ChoiceChip(
                                      label: Text((_award == 'm' ? '⭐' : '☀️') * n),
                                      selected: _awardLevel == n,
                                      onSelected: (_) => setState(() => _awardLevel = _awardLevel == n ? null : n),
                                    ),
                              ],
                            ),
                          ),
                        ],
                        if (_sunMap.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            secondary: const Text('☀️', style: TextStyle(fontSize: 20)),
                            title: Text(tr('Solo con sol ahora')),
                            value: _sunOnly,
                            onChanged: (v) => setState(() => _sunOnly = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (tasteModel.isEmpty)
                  Card(
                    color: AppColors.peachSoft,
                    child: ListTile(
                      leading: Icon(Icons.tips_and_updates_outlined),
                      title: Text(tr('Cuéntanos qué te gusta')),
                      subtitle: Text(
                          tr('Elige tus cocinas favoritas en tu perfil y puntúa sitios: las recomendaciones mejoran.')),
                    ),
                  ),
                if (_cuisine == null && !_sunOnly && _award == null && _rings != 0)
                  for (final (r, km) in wantNear(t.mine, _center.lat, _center.lng, _maxKm))
                    _WantCard(r, km, terrace: _sunMap[r.osmId]),
                Text(trf('{0} sitios que aún no tienes guardados', [list.length]),
                    style: TextStyle(color: Theme.of(context).colorScheme.outline)),
                const SizedBox(height: 6),
                for (final r in list) _RecoCard(r, terrace: _sunMap[r.place.osmId]),
                const SizedBox(height: 12),
                Text(trf('Datos: {0}', [CatalogService.attribution]),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.outline)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Una línea de filtro: icono, nombre y control.
class _FilterRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget child;
  const _FilterRow({required this.icon, required this.label, required this.child});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Icon(icon, size: 18, color: AppColors.muted),
          const SizedBox(width: 8),
          SizedBox(width: 78, child: Text(label, style: TextStyle(color: AppColors.muted, fontSize: 13))),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: child)),
        ],
      );
}

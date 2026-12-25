import 'package:flutter/material.dart';

import '../services/catalog_service.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../theme.dart';
import '../widgets/place_picker.dart';
import 'explore_screen.dart';
import '../l10n/i18n.dart';

/// Buscar un restaurante "sin más": ver su ficha, su Media DuelsEat y, desde ahí,
/// guardarlo en Quiero ir, marcar que has ido, etc. También lleva a Explorar.
class PlaceSearchScreen extends StatefulWidget {
  const PlaceSearchScreen({super.key});

  @override
  State<PlaceSearchScreen> createState() => _PlaceSearchScreenState();
}

class _PlaceSearchScreenState extends State<PlaceSearchScreen> {
  final _q = TextEditingController();
  SearchArea _area = SearchArea.spain;
  Map<String, String> _countries = const {'ES': 'España'};
  List<PlaceResult>? _results;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final list = await CatalogService.countries();
    if (mounted) setState(() => _countries = list);
    final here = LocationService.last;
    if (here != null) {
      final cc = await CatalogService.countryAt(here.lat, here.lng);
      if (mounted) setState(() => CatalogService.country = cc);
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _q.text.trim();
    if (q.length < 2) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await PlacesService.search(q, area: _area);
      if (mounted) setState(() => _results = r);
    } catch (e) {
      if (mounted) setState(() => _error = tr('No se pudo buscar. Prueba de nuevo en unos segundos.'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _chooseCountry() async {
    final cc = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(tr('Buscar en'), style: TextStyle(fontWeight: FontWeight.w800))),
            for (final e in _countries.entries)
              ListTile(
                leading: Icon(e.key == CatalogService.country ? Icons.check_rounded : Icons.public_rounded),
                title: Text(e.value),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ],
        ),
      ),
    );
    if (cc == null || !mounted) return;
    setState(() {
      CatalogService.country = cc;
      _area = SearchArea.spain;
    });
    _search();
  }

  Future<void> _explore() async {
    var here = LocationService.last;
    var label = 'Cerca de ti';
    if (here == null) {
      final p = await pickPlace(context, title: '¿Dónde quieres explorar?');
      if (p == null || !mounted) return;
      here = p.at;
      label = p.label;
    }
    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => ExploreScreen(here: here!, label: label)));
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Buscar'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          TextField(
            controller: _q,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              labelText: tr('Nombre del restaurante (y la ciudad si quieres)'),
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _loading
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : IconButton(
                      tooltip: tr('Buscar'),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      onPressed: _search,
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                avatar: const Icon(Icons.near_me_outlined, size: 18),
                label: Text(tr('Cerca de mí')),
                selected: _area == SearchArea.nearMe,
                onSelected: (_) {
                  setState(() => _area = SearchArea.nearMe);
                  _search();
                },
              ),
              ChoiceChip(
                avatar: const Icon(Icons.public_rounded, size: 18),
                label: Text('Buscar en ${_countries[CatalogService.country] ?? 'España'}'
                    '${_countries.length > 1 ? ' ▾' : ''}'),
                selected: _area == SearchArea.spain,
                onSelected: (_) {
                  if (_area == SearchArea.spain && _countries.length > 1) {
                    _chooseCountry();
                  } else {
                    setState(() => _area = SearchArea.spain);
                    _search();
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            color: AppColors.lavender,
            child: ListTile(
              leading: Icon(Icons.explore_rounded, color: AppColors.aubergineSoft),
              title: Text(tr('Explorar'), style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(tr('Lo que hay cerca o en el lugar que elijas, según tus gustos')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _explore,
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (_results != null && _results!.isEmpty && !_loading)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(tr('No encuentro ese sitio. Prueba añadiendo la ciudad.'),
                  style: TextStyle(color: outline)),
            ),
          for (final p in _results ?? const <PlaceResult>[])
            Card(
              child: ListTile(
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  [if (p.cuisine.isNotEmpty) tr(p.cuisine), p.address, p.zone]
                      .where((t) => t.isNotEmpty)
                      .join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => showPlaceSheet(context, p),
              ),
            ),
        ],
      ),
    );
  }
}

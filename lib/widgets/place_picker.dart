import 'dart:async';

import 'package:flutter/material.dart';

import '../services/catalog_service.dart';
import '../services/location_service.dart';
import '../services/places_service.dart';
import '../l10n/i18n.dart';

/// Un lugar elegido: tu ubicación, una ciudad o un sitio del catálogo.
class PickedPlace {
  final String label;
  final LatLng at;
  final bool isMe;
  const PickedPlace(this.label, this.at, {this.isMe = false});
}

/// Hoja para elegir dónde buscar: "Cerca de mí", una ciudad o pueblo, o cerca de un sitio.
Future<PickedPlace?> pickPlace(BuildContext context, {String title = '¿Dónde buscas?'}) =>
    showModalBottomSheet<PickedPlace>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlacePicker(title: title),
    );

class _PlacePicker extends StatefulWidget {
  final String title;
  const _PlacePicker({required this.title});

  @override
  State<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends State<_PlacePicker> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<CityResult> _cities = const [];
  List<PlaceResult> _places = const [];
  bool _loading = false;
  bool _locating = false;
  int _seq = 0;
  Map<String, String> _countryNames = const {};

  @override
  void initState() {
    super.initState();
    CatalogService.countries().then((m) {
      if (mounted) setState(() => _countryNames = m);
    });
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(v));
  }

  Future<void> _search(String v) async {
    final seq = ++_seq;
    if (v.trim().length < 2) {
      setState(() {
        _cities = const [];
        _places = const [];
      });
      return;
    }
    setState(() => _loading = true);
    final cities = await CatalogService.searchCities(v);
    List<PlaceResult> places = const [];
    try {
      places = await CatalogService.searchSpain(v, limit: 6) ?? const [];
    } catch (_) {}
    if (!mounted || seq != _seq) return;
    setState(() {
      _cities = cities;
      _places = places;
      _loading = false;
    });
  }

  Future<void> _me() async {
    setState(() => _locating = true);
    final here = await LocationService.current();
    if (!mounted) return;
    setState(() => _locating = false);
    if (here == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('No pude saber dónde estás. Revisa el permiso de ubicación.'))),
      );
      return;
    }
    // El país de tu zona pasa a ser el de "Buscar en …".
    CatalogService.country = await CatalogService.countryAt(here.lat, here.lng);
    if (!mounted) return;
    Navigator.pop(context, PickedPlace(tr('Cerca de ti'), here, isMe: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            children: [
              Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              const SizedBox(height: 12),
              TextField(
                controller: _q,
                autofocus: true,
                onChanged: _changed,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr('Ciudad, pueblo o un restaurante de la zona'),
                  suffixIcon: _loading
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                        )
                      : null,
                ),
              ),
              ListTile(
                leading: _locating
                    ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.my_location_rounded),
                title: Text(tr('Cerca de mí')),
                onTap: _locating ? null : _me,
              ),
              if (_cities.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(tr('Ciudades y pueblos'), style: TextStyle(color: outline, fontSize: 12)),
                ),
                for (final c in _cities)
                  ListTile(
                    leading: const Icon(Icons.location_city_rounded),
                    title: Text(c.name),
                    subtitle: Text([
                      if (c.country != CatalogService.country) _countryNames[c.country] ?? c.country,
                      '${c.count} sitios en el catálogo',
                    ].join(' · ')),
                    onTap: () {
                      CatalogService.country = c.country; // buscar después en ese país
                      Navigator.pop(context, PickedPlace(c.name, LatLng(c.lat, c.lng)));
                    },
                  ),
              ],
              if (_places.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(tr('Cerca de un sitio'), style: TextStyle(color: outline, fontSize: 12)),
                ),
                for (final p in _places)
                  ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(p.name),
                    subtitle: Text([p.address, p.zone].where((v) => v.isNotEmpty).join(' · '),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => Navigator.pop(
                        context, PickedPlace(trf('Cerca de {0}', [p.name]), LatLng(p.lat, p.lng))),
                  ),
              ],
              if (!_loading && _q.text.trim().length >= 2 && _cities.isEmpty && _places.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(tr('No encuentro ese lugar. Prueba con el nombre de la ciudad o de un sitio de la zona.'),
                      style: TextStyle(color: outline)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

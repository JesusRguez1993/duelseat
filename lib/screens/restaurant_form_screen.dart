import 'package:flutter/material.dart';

import '../logic/geo.dart';
import '../models/profile.dart' show kCuisineOptions;
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../services/location_service.dart';
import '../services/metrics.dart';
import '../services/places_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/terrace_info.dart';
import '../l10n/i18n.dart';

/// Formulario de restaurante con buscador (OpenStreetMap).
/// Devuelve un [RestaurantDraft] con Navigator.pop.
class RestaurantFormScreen extends StatefulWidget {
  final String title;
  final Restaurant? initial;

  /// Pide la fecha de la visita (duelos y visitados).
  final bool askDate;

  /// Duelos y listas: estado (propuesta, reservado, ya fuimos) con fecha opcional.
  final bool askPlan;
  final String submitLabel;

  const RestaurantFormScreen({
    super.key,
    this.title = 'Nuevo restaurante',
    this.initial,
    this.askDate = false,
    this.askPlan = false,
    this.submitLabel = 'Guardar',
  });

  @override
  State<RestaurantFormScreen> createState() => _RestaurantFormScreenState();
}

class _RestaurantFormScreenState extends State<RestaurantFormScreen> {
  final _query = TextEditingController();
  late final TextEditingController _name;
  late final TextEditingController _zone;
  late final TextEditingController _cuisine;
  final _cuisineFocus = FocusNode();
  late final TextEditingController _address;
  late final TextEditingController _phone;
  late final TextEditingController _website;
  late final TextEditingController _email;
  late final TextEditingController _notes;
  late DateTime _date;
  late String _plan;
  DateTime? _planDate;
  double? _lat;
  double? _lng;
  String _osmId = '';

  bool _searching = false;
  bool _fetchingDetails = false;
  SearchArea _area = SearchArea.spain;
  String? _searchError;
  List<PlaceResult>? _results;
  Set<String> _mineIds = const {}; // resultados que ya están en tus sitios
  bool _showDetails = false;

  // "Buscar en <país>": se deduce de tu ubicación si la compartes; se puede cambiar.
  Map<String, String> _countries = const {'ES': 'España'};
  static bool _countryChosen = false;

  Future<void> _detectCountry() async {
    final list = await CatalogService.countries();
    if (mounted) setState(() => _countries = list);
    final here = LocationService.last;
    if (!_countryChosen && here != null) {
      final cc = await CatalogService.countryAt(here.lat, here.lng);
      if (mounted && !_countryChosen) setState(() => CatalogService.country = cc);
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
    _countryChosen = true;
    setState(() {
      CatalogService.country = cc;
      _area = SearchArea.spain;
    });
  }

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _name = TextEditingController(text: r?.name ?? '');
    _zone = TextEditingController(text: r?.zone ?? '');
    _cuisine = TextEditingController(text: r?.cuisine ?? '');
    _address = TextEditingController(text: r?.address ?? '');
    _phone = TextEditingController(text: r?.phone ?? '');
    _website = TextEditingController(text: r?.website ?? '');
    _email = TextEditingController(text: r?.email ?? '');
    _notes = TextEditingController(text: r?.notes ?? '');
    _date = r?.visitedAt ?? DateTime.now();
    _plan = r?.plan ?? 'idea';
    _detectCountry();
    _planDate = r == null ? null : (r.plan == 'booked' ? r.bookedFor : r.visitedAt);
    _lat = r?.lat;
    _lng = r?.lng;
    _osmId = r?.osmId ?? '';
    _showDetails = r != null;
    // Para ordenar resultados por cercanía si ya hay permiso.
    LocationService.hasPermission().then((ok) async {
      if (!ok) return;
      await LocationService.current(ask: false);
      if (mounted && LocationService.last != null) {
        setState(() => _area = SearchArea.nearMe);
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_query, _name, _zone, _cuisine, _address, _phone, _website, _email, _notes]) {
      c.dispose();
    }
    _cuisineFocus.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.length < 2) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      if (_area == SearchArea.nearMe && LocationService.last == null) {
        await LocationService.current(ask: true);
        if (LocationService.last == null && mounted) {
          setState(() => _area = SearchArea.spain);
          showSnack(context, tr('Sin ubicación: busco en toda España.'));
        }
      }
      // Primero, tus propios sitios (favoritos, visitados, quiero ir) que encajen.
      final mine = await _searchMine(q);
      var res = await PlacesService.search(q, area: _area);
      // Si no hay bares ni restaurantes, busca cualquier lugar con ese nombre.
      if (res.isEmpty && mine.isEmpty) {
        try {
          res = await PlacesService.search(q, area: _area, onlyFood: false);
        } catch (_) {}
      }
      final ids = {for (final m in mine) if (m.osmId.isNotEmpty) m.osmId};
      res = [...mine, ...res.where((p) => !ids.contains(p.osmId))];
      Metrics.log(Ev.placeSearch, {'results': res.length});
      if (!mounted) return;
      setState(() {
        _results = res;
        _mineIds = {for (final m in mine) m.osmId};
      });
    } catch (e) {
      if (mounted) setState(() => _searchError = tr('No se pudo buscar. Prueba de nuevo en unos segundos.'));
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// Tus sitios cuyo nombre (o zona) contiene las palabras buscadas. Una palabra
  /// que no está en el nombre puede ser la ciudad ("chalaco madrid").
  Future<List<PlaceResult>> _searchMine(String q) async {
    try {
      final words = CatalogService.normalize(q).split(' ').where((w) => w.length >= 2).toList();
      if (words.isEmpty) return const [];
      final list = await Db.myRestaurantsStream().first.timeout(const Duration(seconds: 5));
      String stem(String w) => w.length >= 5 ? w.substring(0, w.length - 1) : w;
      final out = <PlaceResult>[];
      for (final r in list) {
        final name = ' ${CatalogService.normalize(r.name)} ';
        final all = ' ${CatalogService.normalize('${r.name} ${r.zone} ${r.address}')} ';
        if (!words.any((w) => name.contains(' ${stem(w)}'))) continue;
        if (!words.every((w) => all.contains(' ${stem(w)}'))) continue;
        out.add(PlaceResult(
          osmId: r.osmId.isNotEmpty ? r.osmId : 'mine/${r.id}',
          name: r.name,
          address: r.address,
          zone: r.zone,
          cuisine: r.cuisine,
          phone: r.phone,
          website: r.website,
          email: r.email,
          lat: r.lat ?? 0,
          lng: r.lng ?? 0,
          kind: 'restaurant',
        ));
      }
      out.sort((a, b) => a.name.length.compareTo(b.name.length));
      return out.take(5).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _pick(PlaceResult p) async {
    if (p.osmId.startsWith('mine/')) {
      _fill(p);
      setState(() {
        _osmId = '';
        if (p.lat == 0 && p.lng == 0) _lat = _lng = null;
      });
      return;
    }
    _fill(p);
    setState(() => _fetchingDetails = true);
    final full = await PlacesService.details(p);
    if (!mounted) return;
    setState(() {
      _fetchingDetails = false;
      if (_cuisine.text.isEmpty && full.cuisine.isNotEmpty) _cuisine.text = full.cuisine;
      if (_phone.text.isEmpty) _phone.text = full.phone;
      if (_website.text.isEmpty) _website.text = full.website;
      if (_email.text.isEmpty) _email.text = full.email;
    });
  }

  void _fill(PlaceResult p) {
    setState(() {
      _name.text = p.name;
      _zone.text = p.zone;
      if (p.cuisine.isNotEmpty) _cuisine.text = p.cuisine;
      _address.text = p.address;
      _phone.text = p.phone;
      _website.text = p.website;
      _email.text = p.email;
      _lat = p.lat;
      _lng = p.lng;
      _osmId = p.osmId;
      _results = null;
      _showDetails = true;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
    );
    if (d != null) setState(() => _date = d);
  }

  Future<void> _pickPlanDate() async {
    final now = DateTime.now();
    final booked = _plan == 'booked';
    final d = await showDatePicker(
      context: context,
      helpText: booked ? tr('¿Para cuándo es la reserva?') : tr('¿Cuándo fuisteis?'),
      initialDate: _planDate ?? now,
      firstDate: DateTime(now.year - 10),
      lastDate: booked ? DateTime(now.year + 2) : now,
    );
    if (d != null) setState(() => _planDate = d);
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, tr('Busca el restaurante o escribe su nombre.'));
      setState(() => _showDetails = true);
      return;
    }
    Navigator.pop(
      context,
      RestaurantDraft(
        name: name,
        zone: _zone.text.trim(),
        cuisine: _cuisine.text.trim(),
        notes: _notes.text.trim(),
        address: _address.text.trim(),
        lat: _lat,
        lng: _lng,
        phone: withPrefix(_phone.text, CatalogService.country),
        website: _website.text.trim(),
        email: _email.text.trim(),
        osmId: _osmId,
        visitedAt: widget.askDate
            ? _date
            : (widget.askPlan && _plan == 'visited' ? _planDate : null),
        plan: widget.askPlan ? _plan : null,
        bookedFor: widget.askPlan && _plan == 'booked' ? _planDate : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final here = LocationService.last;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 32),
            children: [
              // ---------------------------------------------- Buscador
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _query,
                      autofocus: widget.initial == null,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      decoration: InputDecoration(
                        labelText: tr('Buscar restaurante'),
                        hintText: tr('Nombre del sitio, p. ej. "Sala de Despiece"'),
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 56,
                    child: FilledButton(
                      onPressed: _searching ? null : _search,
                      child: _searching
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(tr('Buscar')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.near_me_outlined, size: 18),
                    label: Text(tr('Cerca de mí')),
                    selected: _area == SearchArea.nearMe,
                    onSelected: (_) => setState(() => _area = SearchArea.nearMe),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.public_rounded, size: 18),
                    label: Text('Buscar en ${_countries[CatalogService.country] ?? 'España'}'
                        '${_countries.length > 1 ? ' ▾' : ''}'),
                    selected: _area == SearchArea.spain,
                    // Si ya está elegido, tocarlo otra vez deja cambiar de país.
                    onSelected: (_) => _area == SearchArea.spain && _countries.length > 1
                        ? _chooseCountry()
                        : setState(() => _area = SearchArea.spain),
                  ),
                ],
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(4, 6, 4, 0),
                child: Text(
                    tr('Datos: catálogo DuelsEat (Overture Maps Foundation) y OpenStreetMap. '
                    'Si hay varios con el mismo nombre, añade la ciudad. Si no aparece, rellénalo a mano.'),
                    style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
              if (_searchError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_searchError!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                ),
              if (_results != null) ...[
                const SizedBox(height: 10),
                if (_results!.isEmpty)
                  Card(
                    child: ListTile(
                      title: Text(tr('Sin resultados')),
                      subtitle: Text(tr('Prueba con otro nombre o añade la ciudad.')),
                    ),
                  ),
                for (final p in _results!)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        p.isFoodPlace ? Icons.restaurant_rounded : Icons.place_outlined,
                        color: p.isFoodPlace ? AppColors.aubergineSoft : AppColors.muted,
                      ),
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        [
                          if (p.osmId.startsWith('cp/')) tr('Nuevo · añadido por la comunidad'),
                          if (p.cuisine.isNotEmpty) p.cuisine,
                          p.address,
                        ].where((e) => e.isNotEmpty).join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: p.osmId.startsWith('mine/') || _mineIds.contains(p.osmId)
                          ? Icon(Icons.favorite_rounded, size: 18, color: AppColors.aubergineSoft)
                          : here == null || (p.lat == 0 && p.lng == 0)
                          ? null
                          : Text(fmtDistance(distanceKm(here.lat, here.lng, p.lat, p.lng)),
                              style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      onTap: () => _pick(p),
                    ),
                  ),
              ],

              // --------------------------------------------- Seleccionado
              if (_lat != null && _results == null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.mintSoft,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.place_rounded, color: AppColors.mintInk),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _fetchingDetails
                              ? tr('Buscando teléfono y web…')
                              : (_address.text.isEmpty ? 'Ubicación guardada' : _address.text),
                          style: TextStyle(color: AppColors.mintInk),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _lat = null;
                          _lng = null;
                          _osmId = '';
                        }),
                        child: Text(tr('Quitar')),
                      ),
                    ],
                  ),
                ),
                TerraceInfo(
                  key: ValueKey('$_osmId|${_lat}_$_lng'),
                  placeId: _osmId,
                  name: _name.text,
                  lat: _lat,
                  lng: _lng,
                ),
              ],

              const SizedBox(height: 18),
              if (!_showDetails)
                OutlinedButton.icon(
                  onPressed: () => setState(() => _showDetails = true),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(tr('Rellenar a mano')),
                )
              else ...[
                SectionTitle(tr('Datos del restaurante')),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Nombre *')),
                ),
                const SizedBox(height: 12),
                // "Zona" ya no se pide: sale sola del sitio elegido (barrio o ciudad).
                TextField(
                  controller: _cuisine,
                  focusNode: _cuisineFocus,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: tr('Cocina'),
                    prefixIcon: const Icon(Icons.restaurant_menu_rounded),
                    suffixIcon: PopupMenuButton<String>(
                      tooltip: tr('Elegir cocina'),
                      icon: const Icon(Icons.arrow_drop_down_rounded),
                      onSelected: (v) {
                        if (v == '__otra') {
                          _cuisine.clear();
                          _cuisineFocus.requestFocus();
                        } else {
                          setState(() => _cuisine.text = v);
                        }
                      },
                      itemBuilder: (_) => [
                        for (final c in kCuisineOptions) PopupMenuItem(value: c, child: Text(tr(c))),
                        const PopupMenuDivider(),
                        PopupMenuItem(value: '__otra', child: Text(tr('Otra… (escríbela)'))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _address,
                  decoration: InputDecoration(
                    labelText: tr('Dirección'),
                    prefixIcon: Icon(Icons.place_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('Teléfono'),
                    prefixIcon: const Icon(Icons.phone_outlined),
                    helperText: trf('Si no pones prefijo, se añade {0}', [phonePrefix(CatalogService.country)]),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _website,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: tr('Web o reservas'),
                    prefixIcon: Icon(Icons.language_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: tr('Email'),
                    prefixIcon: Icon(Icons.mail_outline_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: tr('Notas'),
                    hintText: tr('Pedir la tarta de queso, reservar con antelación…'),
                  ),
                ),
              ],
              if (widget.askDate) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.event_rounded),
                    title: Text(tr('Fecha de la visita')),
                    subtitle: Text(fmtDate(_date)),
                    trailing: const Icon(Icons.edit_calendar_outlined),
                    onTap: _pickDate,
                  ),
                ),
              ],
              if (widget.askPlan) ...[
                const SizedBox(height: 16),
                Text(tr('¿En qué punto está?'),
                    style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'idea', label: Text(tr('Propuesta')), icon: Icon(Icons.lightbulb_outline_rounded)),
                    ButtonSegment(value: 'booked', label: Text(tr('Reservado')), icon: Icon(Icons.event_available_rounded)),
                    ButtonSegment(value: 'visited', label: Text(tr('Ya fuimos')), icon: Icon(Icons.check_circle_outline_rounded)),
                  ],
                  selected: {_plan},
                  onSelectionChanged: (v) => setState(() {
                    _plan = v.first;
                    _planDate = null;
                  }),
                ),
                const SizedBox(height: 6),
                if (_plan == 'idea')
                  Text(tr('Sin fecha: ya lo reservaréis o lo marcaréis cuando vayáis.'))
                else
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.event_rounded),
                      title: Text(_plan == 'booked' ? tr('Fecha de la reserva') : tr('Fecha de la visita')),
                      subtitle: Text(_planDate == null ? tr('Opcional · sin fecha') : fmtDate(_planDate)),
                      trailing: _planDate == null
                          ? const Icon(Icons.edit_calendar_outlined)
                          : IconButton(
                              tooltip: tr('Quitar fecha'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => setState(() => _planDate = null),
                            ),
                      onTap: _pickPlanDate,
                    ),
                  ),
              ],
              const SizedBox(height: 24),
              FilledButton(onPressed: _submit, child: Text(widget.submitLabel)),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/restaurant.dart';
import '../services/db.dart';
import '../services/location_service.dart' hide LatLng;
import '../theme.dart';
import 'my_restaurant_actions.dart';
import '../l10n/i18n.dart';

/// Mapa con tus sitios: quiero ir, visitados y favoritos.
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

enum _Show { all, want, visited, favorite }

class _MapScreenState extends State<MapScreen> {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();
  final _map = MapController();
  _Show _show = _Show.all;
  LatLng? _here;
  bool _centered = false;

  static const _madrid = LatLng(40.4168, -3.7038);
  static const _pink = Color(0xFFD6336C);

  @override
  void initState() {
    super.initState();
    LocationService.hasPermission().then((ok) async {
      if (!ok) return;
      final p = await LocationService.current(ask: false);
      if (p != null && mounted) setState(() => _here = LatLng(p.lat, p.lng));
    });
  }

  /// Lista de los sitios sin ubicación, para abrirlos y corregirlos.
  void _showNoLocation(List<Restaurant> list) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                title: Text(tr('Sin ubicación'), style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(tr('Ábrelo → Editar → busca el sitio para que se guarde su ubicación.')),
              ),
              for (final r in list)
                ListTile(
                  title: Text(r.name),
                  subtitle: Text([if (r.address.isNotEmpty) r.address, if (r.zone.isNotEmpty) r.zone].join(' · ')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    showMyRestaurantSheet(context, r);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  bool _visible(Restaurant r) => switch (_show) {
        _Show.all => r.wantToGo || r.visited,
        _Show.want => r.wantToGo,
        _Show.visited => r.visited,
        _Show.favorite => r.favorite,
      };

  ({Color color, IconData icon}) _style(Restaurant r) {
    if (r.favorite && r.visited) return (color: _pink, icon: Icons.favorite_rounded);
    if (r.visited) return (color: AppColors.aubergine, icon: Icons.restaurant_rounded);
    return (color: const Color(0xFFE8916B), icon: Icons.bookmark_rounded);
  }

  void _fit(List<Restaurant> places) {
    if (_centered || places.isEmpty) return;
    _centered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pts = places.map((r) => LatLng(r.lat!, r.lng!)).toList();
      if (pts.length == 1) {
        _map.move(pts.first, 15);
      } else {
        _map.fitCamera(CameraFit.coordinates(
          coordinates: pts,
          padding: const EdgeInsets.fromLTRB(40, 120, 40, 60),
          maxZoom: 15,
        ));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mapa de mis sitios'))),
      body: StreamBuilder<List<Restaurant>>(
        stream: _stream,
        builder: (context, snap) {
          final all = (snap.data ?? const <Restaurant>[]).where((r) => r.hasLocation).toList();
          final places = all.where(_visible).toList();
          final noLoc = (snap.data ?? const <Restaurant>[])
              .where((r) => !r.hasLocation && (r.wantToGo || r.visited))
              .toList();
          final withoutLocation = noLoc.length;
          _fit(all);
          return Stack(
            children: [
              FlutterMap(
                mapController: _map,
                options: MapOptions(
                  initialCenter: _here ?? _madrid,
                  initialZoom: 12,
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'app.duelseat',
                  ),
                  MarkerLayer(
                    markers: [
                      if (_here != null)
                        Marker(
                          point: _here!,
                          width: 22,
                          height: 22,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF2F80ED),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                            ),
                          ),
                        ),
                      for (final r in places)
                        Marker(
                          point: LatLng(r.lat!, r.lng!),
                          width: 40,
                          height: 40,
                          child: Semantics(
                            button: true,
                            label: r.name,
                            child: GestureDetector(
                              onTap: () => showMyRestaurantSheet(context, r),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: _style(r).color,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: Colors.white, width: 2.5),
                                  boxShadow: const [
                                    BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 2)),
                                  ],
                                ),
                                child: Icon(_style(r).icon, color: Colors.white, size: 20),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  RichAttributionWidget(
                    attributions: [
                      TextSourceAttribution(
                        tr('© colaboradores de OpenStreetMap'),
                        onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright'),
                            mode: LaunchMode.externalApplication),
                      ),
                    ],
                  ),
                ],
              ),
              Positioned(
                left: 12,
                right: 12,
                top: 12,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final (v, l) in const [
                                (_Show.all, 'Todos'),
                                (_Show.want, 'Quiero ir'),
                                (_Show.visited, 'Visitados'),
                                (_Show.favorite, 'Favoritos'),
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ChoiceChip(
                                    label: Text(l),
                                    selected: _show == v,
                                    onSelected: (_) => setState(() => _show = v),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (withoutLocation > 0)
                          InkWell(
                            onTap: () => _showNoLocation(noLoc),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                              child: Text(
                                '$withoutLocation ${withoutLocation == 1 ? 'sitio no tiene' : 'sitios no tienen'} '
                                'ubicación · ver cuáles',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.aubergineSoft,
                                    decoration: TextDecoration.underline),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (_here != null)
                Positioned(
                  right: 16,
                  bottom: 40,
                  child: FloatingActionButton.small(
                    heroTag: 'map-here',
                    tooltip: tr('Ir a mi ubicación'),
                    onPressed: () => _map.move(_here!, 15),
                    child: const Icon(Icons.my_location_rounded),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

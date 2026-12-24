import 'package:flutter/material.dart';

import '../logic/geo.dart';
import '../logic/stats.dart';
import '../models/food_list.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/nav.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import 'explore_screen.dart';
import 'notifications_screen.dart';
import '../services/notify.dart';
import '../services/push.dart';
import 'visit_inbox_screen.dart';
import 'reservations_screen.dart';
import 'place_search_screen.dart';
import '../services/reservations.dart';
import '../services/visit_import.dart';
import '../services/metrics.dart';
import '../utils/local_store.dart';
import '../firebase_options.dart';
import '../widgets/invitations.dart';
import 'duel_create_screen.dart';
import 'duel_screen.dart';
import 'friends_screen.dart';
import 'my_restaurant_actions.dart';
import 'profile_screen.dart';
import 'shared_list_screen.dart';
import '../l10n/i18n.dart';

/// Vista inicial: resumen, 3 sitios cercanos de tus listas y duelos pendientes.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

bool _startupLogged = false;

class _HomeScreenState extends State<HomeScreen> {
  late final Stream<UserProfile?> _profile = Db.profileStream(Db.uid);
  // La barra fija tiene sus propias suscripciones (un stream no se puede escuchar dos veces).
  late final Stream<UserProfile?> _profileBar = Db.profileStream(Db.uid);
  late final Stream<List<Friendship>> _friendsBar = Db.friendshipsStream();
  late final Stream<List<Restaurant>> _mine = Db.myRestaurantsStream();
  late final Stream<List<FoodList>> _lists = Db.myListsStream();
  late final Stream<List<Friendship>> _friends = Db.friendshipsStream();
  Future<int> _pending = VisitImport.pendingCount();
  late final Stream<List<Reservation>> _reservations = Reservations.stream();

  LatLng? _here;
  bool _locating = false;
  final _scroll = ScrollController();
  bool _pinned = false;
  bool _askedLocation = false;
  late final Stream<List<Restaurant>> _mineNearby = Db.myRestaurantsStream();
  Future<List<PendingPlace>>? _shared;

  @override
  void initState() {
    super.initState();
    Push.refresh();
    _shared = Db.sharedPendingWithLocation();
    // Cuánto tarda en verse Inicio con tus sitios (para medir la velocidad de la app).
    if (!_startupLogged) {
      _startupLogged = true;
      final cached = pageMillis();
      Db.myRestaurantsStream().first.then((list) {
        Metrics.log('startup', {
          'ms': pageMillis().round(),
          'shellMs': cached.round(),
          'n': list.length,
          'build': kBuild,
        });
      }).catchError((_) {});
    }
    LocationService.hasPermission().then((ok) {
      if (ok) _locate(ask: false);
    });
  }

  Future<void> _locate({bool ask = true}) async {
    setState(() {
      _locating = true;
      _askedLocation = _askedLocation || ask;
    });
    final p = await LocationService.current(ask: ask);
    if (!mounted) return;
    setState(() {
      _here = p;
      _locating = false;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          final pin = n.metrics.pixels > 70;
          if (pin != _pinned) setState(() => _pinned = pin);
          return false;
        },
        child: Stack(
          children: [
            ListView(
        controller: _scroll,
        padding: EdgeInsets.zero,
        children: [
          StreamBuilder<UserProfile?>(
            stream: _profile,
            builder: (context, snap) => _Header(
              profile: snap.data,
              friendRequests: _friends,
            ),
          ),
          Transform.translate(
            offset: const Offset(0, -64),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      StreamBuilder<List<Restaurant>>(
                        stream: _mine,
                        builder: (context, snap) =>
                            _SummaryCard(restaurants: snap.data),
                      ),
                      const InvitationsSection(),
                      ReservationsHomeCard(stream: _reservations),
                      FutureBuilder<int>(
                        future: _pending,
                        builder: (context, snap) {
                          final n = snap.data ?? 0;
                          if (n == 0) return const SizedBox.shrink();
                          return Card(
                            margin: const EdgeInsets.only(top: 12),
                            color: AppColors.mintSoft,
                            child: ListTile(
                              leading: Icon(Icons.fact_check_outlined, color: AppColors.mintInk),
                              title: Text('Tienes $n sitio${n == 1 ? '' : 's'} por revisar',
                                  style: const TextStyle(fontWeight: FontWeight.w800)),
                              subtitle: Text(tr('Precarga: tus reservas y tu cronología')),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const VisitInboxScreen()),
                                );
                                if (mounted) setState(() => _pending = VisitImport.pendingCount());
                              },
                            ),
                          );
                        },
                      ),
                      SectionTitle(
                        tr('Cerca de ti'),
                        trailing: _here == null
                            ? null
                            : IconButton(
                                tooltip: tr('Actualizar ubicación'),
                                icon: const Icon(Icons.my_location_rounded, size: 20),
                                onPressed: _locating ? null : () => _locate(),
                              ),
                      ),
                      StreamBuilder<List<Restaurant>>(
                        stream: _mineNearby,
                        builder: (context, snap) => _nearby(snap.data),
                      ),
                      RecommendationsSection(here: _here, onLocate: () => _locate()),
                      SectionTitle(
                        tr('Duelos pendientes'),
                        trailing: TextButton(
                          onPressed: () => homeTab.value = Tabs.duels,
                          child: Text(tr('Ver todos')),
                        ),
                      ),
                      StreamBuilder<List<FoodList>>(
                        stream: _lists,
                        builder: (context, snap) => _pendingDuels(snap.data),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
            // Al bajar, los botones de arriba se quedan fijos.
            Positioned(
                top: 0,
                left: 0,
                right: 0,
                // Siempre montada (sus streams no se pueden volver a escuchar); solo se muestra al bajar.
                child: IgnorePointer(
                  ignoring: !_pinned,
                  child: AnimatedOpacity(
                    opacity: _pinned ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: Material(
                  color: AppColors.aubergine,
                  elevation: 3,
                  child: SafeArea(
                    bottom: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                          child: StreamBuilder<UserProfile?>(
                            stream: _profileBar,
                            builder: (context, snap) =>
                                _TopButtons(profile: snap.data, friendRequests: _friendsBar),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _nearby(List<Restaurant>? mine) {
    if (_here == null) {
      return _InfoCard(
        icon: Icons.near_me_outlined,
        title: _askedLocation && !_locating
            ? tr('No tenemos tu ubicación')
            : tr('¿Qué tienes cerca?'),
        text: _askedLocation && !_locating
            ? tr('Permite la ubicación en el navegador para ver tus sitios cercanos.')
            : tr('Te propondremos 3 sitios de tus listas que te pillen cerca.'),
        action: FilledButton.icon(
          onPressed: _locating ? null : () => _locate(),
          icon: _locating
              ? const SizedBox(
                  width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.my_location_rounded),
          label: Text(tr('Usar mi ubicación')),
        ),
      );
    }
    return FutureBuilder<List<PendingPlace>>(
      future: _shared,
      builder: (context, snap) {
        if (mine == null || (!snap.hasData && !snap.hasError)) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final here = _here!;
        final wanted = mine.where((r) => r.wantToGo).toList();
        final places = [
          for (final r in wanted)
            if (r.hasLocation) PendingPlace(r, null),
          ...?snap.data,
        ]..sort((a, b) {
            final da = distanceKm(here.lat, here.lng, a.restaurant.lat!, a.restaurant.lng!);
            final db = distanceKm(here.lat, here.lng, b.restaurant.lat!, b.restaurant.lng!);
            return da.compareTo(db);
          });
        if (places.isEmpty) {
          final n = wanted.length;
          return _InfoCard(
            icon: Icons.bookmark_add_outlined,
            title: n == 0 ? tr('Nada en "Quiero ir"') : tr('Tus sitios no tienen ubicación'),
            text: n == 0
                ? tr('Guarda sitios con el buscador y aquí te propondremos los más cercanos.')
                : 'Tienes $n ${n == 1 ? 'sitio' : 'sitios'} en "Quiero ir", pero sin ubicación. '
                    'Ábrelos, pulsa "Editar datos" y búscalos para añadirla.',
            action: FilledButton.icon(
              onPressed: () => addMyRestaurant(context, visited: false),
              icon: const Icon(Icons.search_rounded),
              label: Text(tr('Buscar y guardar')),
            ),
          );
        }
        return Column(
          children: [
            for (final p in places.take(3))
              _NearbyTile(
                place: p,
                km: distanceKm(here.lat, here.lng, p.restaurant.lat!, p.restaurant.lng!),
                onTap: () {
                  if (p.list == null) {
                    showMyRestaurantSheet(context, p.restaurant);
                  } else {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => SharedListScreen(listId: p.list!.id)),
                    );
                  }
                },
              ),
          ],
        );
      },
    );
  }

  Widget _pendingDuels(List<FoodList>? lists) {
    if (lists == null) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final duels = lists.where((l) => l.isDuel && !l.isFinished).toList()
      ..sort((a, b) {
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        final ea = a.endsAt ?? DateTime(2100);
        final eb = b.endsAt ?? DateTime(2100);
        return ea.compareTo(eb);
      });
    if (duels.isEmpty) {
      return _InfoCard(
        icon: Icons.emoji_events_outlined,
        title: tr('Ningún duelo en marcha'),
        text: tr('Reta a tus amigos o a tu pareja: ¿quién elige mejor dónde comer?'),
        action: FilledButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const DuelCreateScreen()),
          ),
          icon: const Icon(Icons.add_rounded),
          label: Text(tr('Crear duelo')),
        ),
      );
    }
    return Column(
      children: [
        for (final d in duels.take(4))
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(14, 6, 10, 6),
              leading: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: d.isActive ? AppColors.mintSoft : AppColors.lavender,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  d.isActive ? Icons.local_fire_department_rounded : Icons.schedule_rounded,
                  color: d.isActive ? AppColors.mintInk : AppColors.aubergineSoft,
                ),
              ),
              title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                d.isActive
                    ? [
                        d.members.values.join(tr(' vs ')),
                        if (d.endMode == 'date' && d.endsAt != null) fmtTimeLeft(d.endsAt!),
                      ].join(' · ')
                    : trf('Esperando rivales · {0} de 10', [d.memberIds.length]),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DuelScreen(listId: d.id)),
              ),
            ),
          ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  final UserProfile? profile;
  final Stream<List<Friendship>> friendRequests;

  const _Header({required this.profile, required this.friendRequests});

  @override
  Widget build(BuildContext context) {
    final alias = profile?.alias ?? '';
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.aubergine,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 92),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TopButtons(profile: profile, friendRequests: friendRequests),
                  const SizedBox(height: 20),
                  Text(
                    alias.isEmpty ? tr('Hola') : trf('Hola, {0}', [alias]),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(tr('¿Dónde comemos hoy?'),
                      style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 16)),
                  const SizedBox(height: 14),
                  // Buscar cualquier sitio "sin más": ver su ficha y su Media DuelsEat.
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.push(
                          context, MaterialPageRoute(builder: (_) => const PlaceSearchScreen())),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded, color: AppColors.aubergine),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(tr('Busca un restaurante'),
                                  style: TextStyle(color: Color(0xFF6B5A73), fontSize: 16)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Perfil, amigos, avisos y logo. Arriba del todo, y fijos al bajar por Inicio.
class _TopButtons extends StatelessWidget {
  final UserProfile? profile;
  final Stream<List<Friendship>> friendRequests;
  const _TopButtons({required this.profile, required this.friendRequests});

  @override
  Widget build(BuildContext context) {
    final alias = profile?.alias ?? '';
    return Row(
                    children: [
                      Tooltip(
                        message: tr('Mi perfil'),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const ProfileScreen()),
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(
                                color: AppColors.peach, shape: BoxShape.circle),
                            child: ProfileAvatar(profile: profile, name: alias, radius: 21),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      StreamBuilder<List<Friendship>>(
                        stream: friendRequests,
                        builder: (context, snap) {
                          final n = (snap.data ?? const <Friendship>[])
                              .where((f) => f.isPending && f.incoming)
                              .length;
                          return Badge(
                            isLabelVisible: n > 0,
                            label: Text('$n'),
                            backgroundColor: AppColors.peach,
                            textColor: AppColors.aubergine,
                            child: IconButton(
                              tooltip: n > 0 ? trf('Tienes {0} solicitudes', [n]) : tr('Añadir amigo'),
                              onPressed: () => n > 0
                                  ? homeTab.value = Tabs.friends
                                  : openFriendSearch(context),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.white.withValues(alpha: 0.14),
                                foregroundColor: Colors.white,
                                fixedSize: const Size(46, 46),
                              ),
                              icon: const Icon(Icons.person_add_alt_1_rounded, size: 22),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 8),
                      const _Bell(),
                      const Spacer(),
                      Image.asset('assets/brand/logo.png', width: 40, height: 40),
                    ],
                  );
  }
}

class _SummaryCard extends StatelessWidget {
  final List<Restaurant>? restaurants;
  const _SummaryCard({required this.restaurants});

  @override
  Widget build(BuildContext context) {
    final all = restaurants ?? const <Restaurant>[];
    final visited = all.where((r) => r.visited).toList()
      ..sort((a, b) => (b.lastVisit ?? DateTime(2000)).compareTo(a.lastVisit ?? DateTime(2000)));
    final saved = all.where((r) => r.wantToGo).length;
    final avg = averageOf(visited.map((r) => r.average));
    final last = visited.isEmpty ? null : visited.first;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(color: Color(0x292A1533), blurRadius: 40, offset: Offset(0, 16)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('Tu resumen'),
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              TextButton(
                onPressed: () => homeTab.value = Tabs.stats,
                child: Text(tr('Mis stats')),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _Metric('${visited.length}', 'visitados', AppColors.lavender, AppColors.lavenderInk),
              const SizedBox(width: 8),
              _Metric(fmtScore(avg), tr('nota media'), AppColors.peachSoft, AppColors.peachInk),
              const SizedBox(width: 8),
              _Metric('$saved', tr('quiero ir'), AppColors.mintSoft, AppColors.mintInk),
            ],
          ),
          if (last != null) ...[
            const SizedBox(height: 14),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => showMyRestaurantSheet(context, last),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(Icons.history_rounded, size: 20, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(
                              text: tr('Último: '), style: TextStyle(color: AppColors.muted)),
                          TextSpan(
                              text: last.name,
                              style: const TextStyle(fontWeight: FontWeight.w600)),
                          if (last.lastVisit != null)
                            TextSpan(
                                text: ' · ${fmtDate(last.lastVisit)}',
                                style: TextStyle(color: AppColors.muted)),
                        ]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ScoreBadge(last.average),
                  ],
                ),
              ),
            ),
          ] else if (restaurants != null) ...[
            const SizedBox(height: 12),
            Text(tr('Cuando valores tu primer restaurante, aquí verás tu resumen.'),
                style: TextStyle(color: AppColors.muted)),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String value;
  final String label;
  final Color background;
  final Color labelColor;
  const _Metric(this.value, this.label, this.background, this.labelColor);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(label, style: TextStyle(fontSize: 12, color: labelColor)),
            ],
          ),
        ),
      );
}

class _NearbyTile extends StatelessWidget {
  final PendingPlace place;
  final double km;
  final VoidCallback onTap;
  const _NearbyTile({required this.place, required this.km, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = place.restaurant;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
        leading: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: AppColors.peachSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(Icons.place_rounded, color: Color(0xFFB4532A)),
        ),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          [
            if (r.cuisine.isNotEmpty) r.cuisine,
            place.list == null ? 'Quiero ir' : 'Lista: ${place.list!.name}',
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.mintSoft,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(fmtDistance(km),
              style: TextStyle(
                  color: AppColors.mintInk, fontWeight: FontWeight.w700, fontSize: 13)),
        ),
        onTap: onTap,
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;
  const _InfoCard({required this.icon, required this.title, required this.text, this.action});

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: AppColors.aubergineSoft),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(text, style: TextStyle(color: AppColors.muted)),
              if (action != null) ...[const SizedBox(height: 14), action!],
            ],
          ),
        ),
      );
}


/// Campana de avisos con el número sin leer.
class _Bell extends StatefulWidget {
  const _Bell();

  @override
  State<_Bell> createState() => _BellState();
}

class _BellState extends State<_Bell> {
  late final Stream<int> _unread = Notify.unread();

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
        stream: _unread,
        builder: (context, snap) {
          final n = snap.data ?? 0;
          return Badge(
            isLabelVisible: n > 0,
            label: Text('$n'),
            backgroundColor: AppColors.peach,
            textColor: AppColors.aubergine,
            child: IconButton(
              tooltip: tr('Avisos'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              ),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.14),
                foregroundColor: Colors.white,
                fixedSize: const Size(46, 46),
              ),
              icon: Icon(
                  n > 0 ? Icons.notifications_active_rounded : Icons.notifications_none_rounded,
                  size: 22),
            ),
          );
        },
      );
}

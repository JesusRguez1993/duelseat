import 'package:flutter/material.dart';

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
import 'explore_screen.dart';
import 'terraces_screen.dart';
import 'duel_express.dart';
import 'lists_screen.dart';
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
import 'duel_screen.dart';
import 'friends_screen.dart';
import 'my_restaurant_actions.dart';
import 'profile_screen.dart';
import 'shared_list_screen.dart';
import '../l10n/i18n.dart';
import 'tutorial_screen.dart';

/// Inicio: buscador, resumen breve, reservas, Terrazas y Duelos a la vista y un único
/// "Cerca de ti". La primera vez, una sola pregunta para empezar.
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
  late final Stream<List<FoodList>> _listsTop = Db.myListsStream();
  bool _firstDismissed = false;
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
            offset: const Offset(0, -40),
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
                        builder: (context, snap) => StreamBuilder<List<FoodList>>(
                          stream: _listsTop,
                          builder: (context, ls) {
                            final mine = snap.data;
                            final lists = ls.data;
                            final firstTime = mine != null && lists != null && mine.isEmpty &&
                                lists.isEmpty && localGet('firstStepsDone') != '1';
                            if (firstTime && !_firstDismissed) {
                              return _FirstSteps(onDismiss: () {
                                localSet('firstStepsDone', '1');
                                setState(() => _firstDismissed = true);
                              });
                            }
                            return _SummaryCard(restaurants: mine);
                          },
                        ),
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
                      const SizedBox(height: 14),
                      // Nuestros dos puntos fuertes, a la vista sin bajar.
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _BigTile(
                                key: TourKeys.terraces,
                                emoji: '☀️',
                                title: tr('Terrazas al sol'),
                                text: tr('¿Dónde da el sol ahora?'),
                                color: const Color(0xFFFFF1C9),
                                ink: const Color(0xFF6B4A00),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => TerracesScreen(here: _here)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: StreamBuilder<List<FoodList>>(
                                stream: _lists,
                                builder: (context, snap) => _duelsTile(snap.data),
                              ),
                            ),
                          ],
                        ),
                      ),
                      NearYouSection(
                        here: _here,
                        locating: _locating,
                        onLocate: () => _locate(),
                        shared: _shared,
                        onOpenShared: (p) => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => SharedListScreen(listId: p.list!.id)),
                        ),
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

  /// Tarjeta de Duelos: cuántos en marcha, esperando o pidiendo tu respuesta.
  Widget _duelsTile(List<FoodList>? lists) {
    final duels = (lists ?? const <FoodList>[]).where((l) => l.isDuel).toList();
    final active = duels.where((d) => d.isActive).length;
    final lobby = duels.where((d) => d.isLobby).length;
    final text = lists == null
        ? '…'
        : active > 0
            ? (active == 1 ? tr('1 en marcha') : trf('{0} en marcha', [active])) +
                (lobby > 0 ? ' · ${trf('{0} esperando', [lobby])}' : '')
            : lobby > 0
                ? trf('{0} esperando rivales', [lobby])
                : tr('¿Quién elige mejor? Reta a alguien');
    return _BigTile(
      emoji: '⚔️',
      title: tr('Duelos'),
      text: text,
      color: AppColors.lavender,
      ink: AppColors.lavenderInk,
      badge: active > 0 ? '$active' : null,
      onTap: () => homeTab.value = Tabs.duels,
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
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 60),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _TopButtons(profile: profile, friendRequests: friendRequests, tour: true),
                  const SizedBox(height: 16),
                  Text(
                    alias.isEmpty ? tr('Hola') : trf('Hola, {0}', [alias]),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Buscar cualquier sitio "sin más": ver su ficha y su Media DuelsEat.
                  KeyedSubtree(key: TourKeys.search, child: Material(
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
                              child: Text(tr('¿Dónde comemos hoy?'),
                                  style: TextStyle(color: Color(0xFF6B5A73), fontSize: 16)),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )),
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
  /// Solo la cabecera de Inicio lleva la clave de la guía (la barra fija es una copia).
  final bool tour;
  const _TopButtons({required this.profile, required this.friendRequests, this.tour = false});

  @override
  Widget build(BuildContext context) {
    final alias = profile?.alias ?? '';
    return Row(
      children: [
        KeyedSubtree(key: tour ? TourKeys.avatar : null, child: Tooltip(
          message: tr('Mi perfil'),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(color: AppColors.peach, shape: BoxShape.circle),
              child: ProfileAvatar(profile: profile, name: alias, radius: 21),
            ),
          ),
        )),
        const SizedBox(width: 10),
        Image.asset('assets/brand/logo.png', width: 36, height: 36),
        const Spacer(),
        StreamBuilder<List<Friendship>>(
          stream: friendRequests,
          builder: (context, snap) {
            final n = (snap.data ?? const <Friendship>[]).where((f) => f.isPending && f.incoming).length;
            return Badge(
              isLabelVisible: n > 0,
              label: Text('$n'),
              backgroundColor: AppColors.peach,
              textColor: AppColors.aubergine,
              child: IconButton(
                tooltip: n > 0 ? trf('Tienes {0} solicitudes', [n]) : tr('Añadir amigo'),
                onPressed: () => n > 0 ? homeTab.value = Tabs.friends : openFriendSearch(context),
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
      ],
    );
  }
}

/// Resumen breve: una sola fila. El detalle está en Mis stats.
class _SummaryCard extends StatelessWidget {
  final List<Restaurant>? restaurants;
  const _SummaryCard({required this.restaurants});

  @override
  Widget build(BuildContext context) {
    final all = restaurants ?? const <Restaurant>[];
    final visited = all.where((r) => r.visited).toList();
    final saved = all.where((r) => r.wantToGo && !r.visited).length;
    final avg = averageOf(visited.map((r) => r.average));
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(22),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => homeTab.value = Tabs.stats,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: const [BoxShadow(color: Color(0x1F2A1533), blurRadius: 28, offset: Offset(0, 10))],
          ),
          child: Row(
            children: [
              _Metric('${visited.length}', tr('visitados'), AppColors.lavenderInk, Icons.check_circle_rounded),
              _Metric(fmtScore(avg), tr('tu media'), AppColors.peachInk, Icons.star_rounded),
              _Metric('$saved', tr('quiero ir'), AppColors.mintInk, Icons.favorite_rounded),
              Icon(Icons.chevron_right_rounded, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  final String value;
  final String label;
  final Color labelColor;
  final IconData icon;
  const _Metric(this.value, this.label, this.labelColor, this.icon);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 17, color: labelColor),
                const SizedBox(width: 5),
                Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ],
            ),
            Text(label, style: TextStyle(fontSize: 12, color: labelColor)),
          ],
        ),
      );
}

/// Tarjeta grande de Inicio (Terrazas al sol, Duelos).
class _BigTile extends StatelessWidget {
  final String emoji;
  final String title;
  final String text;
  final Color color;
  final Color ink;
  final String? badge;
  final VoidCallback onTap;
  const _BigTile({
    super.key,
    required this.emoji,
    required this.title,
    required this.text,
    required this.color,
    required this.ink,
    required this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(emoji, style: const TextStyle(fontSize: 40, height: 1.1)),
                      const SizedBox(height: 6),
                      Text(title,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: ink)),
                      const SizedBox(height: 2),
                      Text(text,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(fontSize: 13, color: ink.withValues(alpha: 0.85))),
                    ],
                  ),
                ),
              ),
              if (badge != null)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 26),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.peach,
                      borderRadius: BorderRadius.circular(13),
                      boxShadow: const [BoxShadow(color: Color(0x332A1533), blurRadius: 6, offset: Offset(0, 2))],
                    ),
                    child: Text(badge!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: AppColors.aubergine)),
                  ),
                ),
            ],
          ),
        ),
      );
}

/// Primera vez: una sola pregunta para empezar por lo que más te sirve.
class _FirstSteps extends StatelessWidget {
  final VoidCallback onDismiss;
  const _FirstSteps({required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    Widget option(String emoji, String title, String text, VoidCallback onTap) => Card(
          margin: const EdgeInsets.only(top: 8),
          color: AppColors.lavender,
          child: ListTile(
            leading: Text(emoji, style: const TextStyle(fontSize: 28)),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(text),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: onTap,
          ),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
        boxShadow: const [BoxShadow(color: Color(0x292A1533), blurRadius: 40, offset: Offset(0, 16))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tr('¿Con quién sales a comer?'),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
              ),
              IconButton(tooltip: tr('Cerrar'), onPressed: onDismiss, icon: const Icon(Icons.close_rounded)),
            ],
          ),
          Text(tr('Empieza por lo que más te sirva. Lo demás, cuando quieras.'),
              style: TextStyle(color: AppColors.muted)),
          option('⚔️', tr('Con amigos'), tr('Un duelo exprés: ¿quién elige mejor sitio?'), () async {
            final id = await expressDuelFlow(context);
            if (id != null && context.mounted) {
              onDismiss();
              Navigator.push(context, MaterialPageRoute(builder: (_) => DuelScreen(listId: id)));
            }
          }),
          option('💑', tr('Con mi pareja'), tr('Una lista compartida para apuntar sitios juntos'), () {
            onDismiss();
            Navigator.push(context, MaterialPageRoute(builder: (_) => const ListsScreen()));
          }),
          option('🙋', tr('Por mi cuenta'), tr('Guarda tu primer sitio en "Quiero ir"'), () {
            onDismiss();
            addMyRestaurant(context, visited: false);
          }),
        ],
      ),
    );
  }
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

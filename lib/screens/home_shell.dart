import 'package:flutter/material.dart';

import '../services/db.dart';
import '../services/metrics.dart';
import '../widgets/common.dart';
import '../theme.dart';
import '../utils/back_history.dart';
import '../utils/invite_link.dart';
import '../utils/nav.dart';
import 'join_flow.dart';
import 'duels_screen.dart';
import 'friends_screen.dart';
import 'home_screen.dart';
import 'my_restaurants_screen.dart';
import 'stats_screen.dart';
import '../l10n/i18n.dart';
import 'tutorial_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  const _NavItem(this.icon, this.selectedIcon, this.label);
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int get _index => homeTab.value;

  static const _pages = <Widget>[
    HomeScreen(),
    DuelsScreen(),
    MyRestaurantsScreen(),
    FriendsScreen(),
    StatsScreen(),
  ];

  static const _items = [
    _NavItem(Icons.home_outlined, Icons.home_rounded, 'Inicio'),
    _NavItem(Icons.emoji_events_outlined, Icons.emoji_events_rounded, 'Duelos'),
    _NavItem(Icons.bookmark_outline_rounded, Icons.bookmark_rounded, 'Mis sitios'),
    _NavItem(Icons.group_outlined, Icons.group_rounded, 'Amigos'),
    _NavItem(Icons.insights_outlined, Icons.insights_rounded, 'Mis stats'),
  ];

  // Cada pestaña se construye la primera vez que la abres (no todas al arrancar).
  final Set<int> _built = {Tabs.home};

  void _onTab() => setState(() => _built.add(_index));

  @override
  void initState() {
    super.initState();
    homeTab.value = Tabs.home;
    homeTab.addListener(_onTab);
    BackHistory.shellVisible = true;
    WidgetsBinding.instance.addObserver(this);
    Metrics.markActive();
    // Si se abrió la app con un enlace de invitación, unirse y abrir el duelo o la lista.
    // Enlace de "vente a DuelsEat" de un amigo: le mandamos la solicitud de amistad.
    final friend = InviteLink.takeFriend();
    if (friend != null && friend != Db.uid) {
      Db.getProfile(friend).then((p) async {
        if (p == null) return;
        await Db.sendFriendRequest(friend, viaInvite: true);
        if (mounted) showSnack(context, trf('Solicitud de amistad enviada a {0} 👋', [p.alias]));
      }).catchError((_) {});
    }
    // Guía de bienvenida: una vez por persona (nuevos y ya registrados).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Tutorial.maybeShow(context);
    });
    final code = InviteLink.take();
    if (code != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) joinCodeAndOpen(context, code, fromLink: true);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) Metrics.markActive();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    homeTab.removeListener(_onTab);
    BackHistory.shellVisible = false;
    BackHistory.sync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Atrás en una pestaña que no es Inicio vuelve a Inicio (en la app de Android; en la
    // web lo hace BackHistory).
    return PopScope(
      canPop: _index == Tabs.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index != Tabs.home) homeTab.value = Tabs.home;
      },
      child: Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _built.contains(i) || i == _index ? _pages[i] : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(26),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F2A1533),
                    blurRadius: 30,
                    offset: Offset(0, 10),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < _items.length; i++) _button(i),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }

  Widget _button(int i) {
    final item = _items[i];
    final selected = i == _index;
    return Semantics(
      key: TourKeys.nav[i],
      selected: selected,
      button: true,
      label: tr(item.label),
      child: Material(
        color: selected ? AppColors.lavender : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => homeTab.value = i,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 48,
            padding: EdgeInsets.symmetric(horizontal: selected ? 14 : 11),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  color: selected ? AppColors.aubergineSoft : AppColors.muted,
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Text(
                    tr(item.label),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.aubergineSoft,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

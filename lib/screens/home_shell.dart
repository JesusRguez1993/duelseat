import 'package:flutter/material.dart';

import '../theme.dart';
import 'duels_screen.dart';
import 'lists_screen.dart';
import 'my_restaurants_screen.dart';
import 'profile_screen.dart';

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

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _pages = <Widget>[
    DuelsScreen(),
    MyRestaurantsScreen(),
    ListsScreen(),
    ProfileScreen(),
  ];

  static const _items = [
    _NavItem(Icons.emoji_events_outlined, Icons.emoji_events_rounded, 'Duelos'),
    _NavItem(Icons.restaurant_outlined, Icons.restaurant_rounded, 'Mis sitios'),
    _NavItem(Icons.groups_outlined, Icons.groups_rounded, 'Listas'),
    _NavItem(Icons.person_outline_rounded, Icons.person_rounded, 'Perfil'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: Colors.white,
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
    );
  }

  Widget _button(int i) {
    final item = _items[i];
    final selected = i == _index;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: Material(
        color: selected ? AppColors.lavender : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => setState(() => _index = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 48,
            padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? item.selectedIcon : item.icon,
                  color: selected ? AppColors.aubergine : AppColors.muted,
                ),
                if (selected) ...[
                  const SizedBox(width: 6),
                  Text(
                    item.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.aubergine,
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

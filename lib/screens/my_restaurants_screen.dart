import 'package:flutter/material.dart';

import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'join_flow.dart';
import 'lists_screen.dart';
import 'my_restaurant_actions.dart';

/// Mis sitios: restaurantes guardados (pendientes) y listas compartidas.
/// Los visitados viven en "Mis stats".
class MyRestaurantsScreen extends StatelessWidget {
  const MyRestaurantsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mis sitios'),
          actions: [
            IconButton(
              tooltip: 'Unirme a una lista con código',
              icon: const Icon(Icons.group_add_outlined),
              onPressed: () => joinWithCodeFlow(context),
            ),
            const SizedBox(width: 6),
          ],
          bottom: const TabBar(
            tabs: [Tab(text: 'Guardados'), Tab(text: 'Listas compartidas')],
          ),
        ),
        body: const TabBarView(
          children: [_SavedView(), ListsScreen(embedded: true)],
        ),
      ),
    );
  }
}

class _SavedView extends StatefulWidget {
  const _SavedView();

  @override
  State<_SavedView> createState() => _SavedViewState();
}

class _SavedViewState extends State<_SavedView> {
  late final Stream<List<Restaurant>> _stream = Db.myRestaurantsStream();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => addMyRestaurant(context, visited: false),
        icon: const Icon(Icons.bookmark_add_outlined),
        label: const Text('Guardar sitio'),
      ),
      body: StreamBuilder<List<Restaurant>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final pending = snap.data!.where((r) => !r.visited).toList()
            ..sort((a, b) => (b.createdAt ?? DateTime.now())
                .compareTo(a.createdAt ?? DateTime.now()));
          if (pending.isEmpty) {
            return const EmptyState(
              emoji: '🔖',
              title: 'Nada guardado',
              message: 'Guarda aquí los sitios a los que quieres ir. '
                  'Cuando vayas, valóralo y pasará a Mis stats.',
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 110),
                itemCount: pending.length,
                itemBuilder: (context, i) => _SavedTile(pending[i]),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SavedTile extends StatelessWidget {
  final Restaurant r;
  const _SavedTile(this.r);

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        leading: Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: AppColors.peachSoft,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(
            r.hasLocation ? Icons.place_rounded : Icons.restaurant_rounded,
            color: const Color(0xFFB4532A),
          ),
        ),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: r.subtitle.isEmpty ? null : Text(r.subtitle),
        trailing: TextButton(
          onPressed: () => rateMyRestaurant(context, r),
          child: const Text('He ido'),
        ),
        onTap: () => showMyRestaurantSheet(context, r),
      ),
    );
  }
}

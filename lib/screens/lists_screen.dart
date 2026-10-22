import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../widgets/common.dart';
import 'join_flow.dart';
import 'shared_list_screen.dart';

/// Listas compartidas (con la pareja, amigos…).
class ListsScreen extends StatefulWidget {
  /// Dentro de otra pantalla (sin barra superior propia).
  final bool embedded;
  const ListsScreen({super.key, this.embedded = false});

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  late final Stream<List<FoodList>> _stream = Db.myListsStream();

  Future<void> _create() async {
    final name = await textDialog(context,
        title: 'Nueva lista compartida',
        label: 'Nombre (p. ej. "Sitios con Laura")',
        confirm: 'Crear');
    if (name == null || !mounted) return;
    try {
      final id = await Db.createList(type: 'shared', name: name);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SharedListScreen(listId: id)),
      );
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo crear: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: widget.embedded ? null : AppBar(
        title: const Text('Listas compartidas'),
        actions: [
          IconButton(
            tooltip: 'Unirme con código',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => joinWithCodeFlow(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: widget.embedded ? null : 'fab-lists',
        onPressed: _create,
        icon: const Icon(Icons.playlist_add_rounded),
        label: const Text('Nueva lista'),
      ),
      body: StreamBuilder<List<FoodList>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lists = snap.data!.where((l) => !l.isDuel).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          if (lists.isEmpty) {
            return EmptyState(
              emoji: '👫',
              title: 'Sin listas compartidas',
              message:
                  'Crea una lista para apuntar sitios con tu pareja o tus amigos, '
                  'o únete a una con su código.',
              action: OutlinedButton.icon(
                onPressed: () => joinWithCodeFlow(context),
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Tengo un código'),
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            itemCount: lists.length,
            itemBuilder: (context, i) {
              final l = lists[i];
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Text('📋')),
                  title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(l.members.values.join(', ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => SharedListScreen(listId: l.id)),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

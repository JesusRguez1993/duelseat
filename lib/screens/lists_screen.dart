import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../widgets/common.dart';
import 'join_flow.dart';
import 'shared_list_screen.dart';
import '../l10n/i18n.dart';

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
  late final Stream<List<FoodList>> _invites = Db.listInvitationsStream();

  Widget _invitations() => StreamBuilder<List<FoodList>>(
        stream: _invites,
        builder: (context, snap) {
          final items = snap.data ?? const <FoodList>[];
          if (items.isEmpty) return const SizedBox.shrink();
          return Column(
            children: [
              for (final l in items)
                Card(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  child: ListTile(
                    leading: const Text('💌', style: TextStyle(fontSize: 26)),
                    title: Text(trf('{0} te invita a "{1}"', [l.alias(l.ownerId), l.name]),
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text(l.invitedViewerIds.contains(Db.uid) ? tr('Para verla') : tr('Para añadir sitios juntos')),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: tr('No, gracias'),
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Db.declineListInvite(l),
                        ),
                        IconButton.filled(
                          tooltip: tr('Unirme'),
                          icon: const Icon(Icons.check_rounded),
                          onPressed: () async {
                            await Db.acceptListInvite(l);
                            if (!context.mounted) return;
                            Navigator.push(context,
                                MaterialPageRoute(builder: (_) => SharedListScreen(listId: l.id)));
                          },
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );

  Future<void> _create() async {
    final name = await textDialog(context,
        title: tr('Nueva lista compartida'),
        label: tr('Nombre (p. ej. "Sitios con Laura")'),
        confirm: tr('Crear'));
    if (name == null || !mounted) return;
    try {
      final id = await Db.createList(type: 'shared', name: name);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => SharedListScreen(listId: id)),
      );
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo crear: {0}', [e]));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: widget.embedded ? null : AppBar(
        title: Text(tr('Listas compartidas')),
        actions: [
          IconButton(
            tooltip: tr('Unirme con código'),
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => joinWithCodeFlow(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: widget.embedded ? null : 'fab-lists',
        onPressed: _create,
        icon: const Icon(Icons.playlist_add_rounded),
        label: Text(tr('Nueva lista')),
      ),
      body: StreamBuilder<List<FoodList>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text(trf('Error: {0}', [snap.error])));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final lists = snap.data!.where((l) => !l.isDuel).toList()
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
          if (lists.isEmpty) {
            return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
              _invitations(),
              EmptyState(
              inList: true,
              emoji: '👫',
              title: tr('Sin listas compartidas'),
              message:
                  tr('Crea una lista para apuntar sitios con tu pareja o tus amigos, '
                  'o únete a una con su código.'),
              action: OutlinedButton.icon(
                onPressed: () => joinWithCodeFlow(context),
                icon: const Icon(Icons.group_add_outlined),
                label: Text(tr('Tengo un código')),
              ),
            ),
            ]);
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
            itemCount: lists.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return _invitations();
              final l = lists[i - 1];
              final role = l.isViewer(Db.uid) ? ' · ${tr('solo ver')}' : '';
              return Card(
                child: ListTile(
                  leading: const CircleAvatar(child: Text('📋')),
                  title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${l.members.values.join(', ')}$role'),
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

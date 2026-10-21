import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'duel_create_screen.dart';
import 'duel_screen.dart';
import 'join_flow.dart';

class DuelsScreen extends StatefulWidget {
  const DuelsScreen({super.key});

  @override
  State<DuelsScreen> createState() => _DuelsScreenState();
}

class _DuelsScreenState extends State<DuelsScreen> {
  late final Stream<List<FoodList>> _stream = Db.myListsStream();

  void _create() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DuelCreateScreen()),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Duelos'),
        actions: [
          IconButton(
            tooltip: '¿Cómo funciona?',
            icon: const Icon(Icons.help_outline),
            onPressed: () => showHowItWorks(context),
          ),
          IconButton(
            tooltip: 'Unirme con código',
            icon: const Icon(Icons.group_add_outlined),
            onPressed: () => joinWithCodeFlow(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-duels',
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Nuevo duelo'),
      ),
      body: StreamBuilder<List<FoodList>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Error: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final duels = snap.data!.where((l) => l.isDuel).toList()
            ..sort((a, b) => (b.createdAt ?? DateTime.now())
                .compareTo(a.createdAt ?? DateTime.now()));
          if (duels.isEmpty) {
            return EmptyState(
              emoji: '⚔️',
              title: 'Aún no tienes duelos',
              message: 'Reta a tu pareja o a tus amigos: cada uno propone '
                  'restaurantes, todos los puntuáis en secreto y al final '
                  'se ve quién elige mejor.',
              action: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: _create,
                    icon: const Icon(Icons.add),
                    label: const Text('Crear duelo'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => joinWithCodeFlow(context),
                    icon: const Icon(Icons.group_add_outlined),
                    label: const Text('Tengo un código'),
                  ),
                ],
              ),
            );
          }
          final active = duels.where((d) => d.isActive).toList();
          final lobby = duels.where((d) => d.isLobby).toList();
          final finished = duels.where((d) => d.isFinished).toList();
          return ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
            children: [
              if (active.isNotEmpty) ...[
                const SectionTitle('En marcha'),
                for (final d in active) _DuelTile(d),
              ],
              if (lobby.isNotEmpty) ...[
                const SectionTitle('Esperando participantes'),
                for (final d in lobby) _DuelTile(d),
              ],
              if (finished.isNotEmpty) ...[
                const SectionTitle('Terminados'),
                for (final d in finished) _DuelTile(d),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _DuelTile extends StatelessWidget {
  final FoodList d;
  const _DuelTile(this.d);

  String get _status {
    if (d.isLobby) return 'Esperando a que empiece';
    if (d.isFinished) return 'Terminado · ver resultados';
    if (d.endMode == 'date' && d.endsAt != null) {
      return 'Hasta el ${fmtDate(d.endsAt)} · ${fmtTimeLeft(d.endsAt!)}';
    }
    return '${d.perPerson} restaurantes por persona';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final emoji = d.isFinished ? '🏁' : (d.isLobby ? '⏳' : '🔥');
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: scheme.primaryContainer,
          child: Text(emoji, style: const TextStyle(fontSize: 20)),
        ),
        title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text('${d.members.values.join(' vs ')}\n$_status'),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DuelScreen(listId: d.id)),
        ),
      ),
    );
  }
}

void showHowItWorks(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text('¿Cómo funciona un duelo?',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            SizedBox(height: 12),
            _Step('1', 'Crea el duelo',
                'Elige cuándo termina (por tiempo o por nº de restaurantes por persona), qué apartados se puntúan y el premio para el ganador.'),
            _Step('2', 'Invita',
                'Comparte el código. Pueden jugar hasta 10 personas. Cuando estéis todos, quien lo creó lo empieza.'),
            _Step('3', 'Proponed y id juntos',
                'Cada uno propone sus restaurantes. Vais todos juntos y cada uno puntúa en secreto de 0 a 5 estrellas (con medias) o "No aplica".'),
            _Step('4', 'Resultados',
                'Al terminar se calcula la media por apartado y la total. Gana quien tenga mejor nota según la regla elegida, y hay premios de broma: el más agarrado, el Lobo de Wall Street…'),
          ],
        ),
      ),
    ),
  );
}

class _Step extends StatelessWidget {
  final String n;
  final String title;
  final String text;
  const _Step(this.n, this.title, this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(radius: 14, child: Text(n)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(text),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

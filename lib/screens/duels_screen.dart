import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/invitations.dart';
import 'duel_create_screen.dart';
import 'duel_express.dart';
import 'duel_screen.dart';
import 'join_flow.dart';
import '../l10n/i18n.dart';
import 'tutorial_screen.dart';

class DuelsScreen extends StatefulWidget {
  const DuelsScreen({super.key});

  @override
  State<DuelsScreen> createState() => _DuelsScreenState();
}

class _DuelsScreenState extends State<DuelsScreen> {
  late final Stream<List<FoodList>> _stream = Db.myListsStream();

  /// null = elegir automáticamente la primera sección con duelos.
  String? _filter;

  /// El botón "Nuevo duelo" abierto en sus dos opciones.
  bool _fabOpen = false;

  void _create() => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const DuelCreateScreen()),
      );

  Future<void> _express() async {
    final id = await expressDuelFlow(context);
    if (id == null || !mounted) return;
    _open(FoodList(id: id, type: 'duel', name: '', ownerId: '', memberIds: const [], members: const {}, inviteCode: ''));
  }

  void _open(FoodList d) => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => DuelScreen(listId: d.id)),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Un solo botón "Nuevo duelo": al tocarlo nacen de él, justo encima y del mismo
      // ancho, las dos opciones (normal o exprés). El botón no se mueve ni cambia de texto.
      floatingActionButton: IntrinsicWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: Alignment.bottomCenter,
              child: !_fabOpen
                  ? const SizedBox.shrink()
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FloatingActionButton.extended(
                          heroTag: 'fab-express',
                          onPressed: () {
                            setState(() => _fabOpen = false);
                            _express();
                          },
                          backgroundColor: AppColors.peach,
                          foregroundColor: AppColors.aubergine,
                          icon: const Text('⚡', style: TextStyle(fontSize: 18)),
                          label: Text(tr('Exprés')),
                        ),
                        const SizedBox(height: 8),
                        FloatingActionButton.extended(
                          heroTag: 'fab-normal',
                          onPressed: () {
                            setState(() => _fabOpen = false);
                            _create();
                          },
                          icon: const Text('⚔️', style: TextStyle(fontSize: 18)),
                          label: Text(tr('Normal')),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
            ),
            FloatingActionButton.extended(
              key: TourKeys.duelFab,
              heroTag: 'fab-duels',
              onPressed: () => setState(() => _fabOpen = !_fabOpen),
              icon: AnimatedRotation(
                turns: _fabOpen ? 0.125 : 0,
                duration: const Duration(milliseconds: 180),
                child: const Icon(Icons.add_rounded),
              ),
              label: Text(tr('Nuevo duelo')),
            ),
          ],
        ),
      ),
      body: StreamBuilder<List<FoodList>>(
        stream: _stream,
        builder: (context, snap) {
          final loading = !snap.hasData && !snap.hasError;
          final duels = (snap.data ?? const <FoodList>[]).where((l) => l.isDuel).toList()
            ..sort((a, b) => (b.createdAt ?? DateTime.now())
                .compareTo(a.createdAt ?? DateTime.now()));
          final groups = <String, List<FoodList>>{
            'active': duels.where((d) => d.isActive).toList(),
            'lobby': duels.where((d) => d.isLobby).toList(),
            'finished': duels.where((d) => d.isFinished).toList(),
          };
          final filter = _filter ??
              groups.entries
                  .firstWhere((e) => e.value.isNotEmpty,
                      orElse: () => const MapEntry('active', <FoodList>[]))
                  .key;
          final shown = groups[filter]!;

          return ListView(
            padding: EdgeInsets.zero,
            children: [
              _Header(
                counts: {for (final e in groups.entries) e.key: e.value.length},
                selected: filter,
                onSelect: (f) => setState(() => _filter = f),
                onJoin: () => joinWithCodeFlow(context),
                onHelp: () => showHowItWorks(context),
              ),
              Transform.translate(
                offset: const Offset(0, -56),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (snap.hasError)
                            _WhiteBox(child: Text(trf('Error: {0}', [snap.error])))
                          else if (loading)
                            const _WhiteBox(
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (duels.isEmpty)
                            _EmptyDuels(onCreate: _create, onJoin: () => joinWithCodeFlow(context))
                          else if (shown.isEmpty)
                            _WhiteBox(
                              child: Text(
                                switch (filter) {
                                  'active' => 'No tienes duelos en marcha.',
                                  'lobby' => 'Ningún duelo esperando rivales.',
                                  _ => 'Aún no has terminado ningún duelo.',
                                },
                                style: TextStyle(color: AppColors.muted),
                              ),
                            )
                          else
                            for (final d in shown)
                              d.isActive
                                  ? _ActiveDuelCard(duel: d, onTap: () => _open(d))
                                  : _CompactDuelTile(duel: d, onTap: () => _open(d)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: const InvitationsSection(
                    padding: EdgeInsets.fromLTRB(18, 0, 18, 0),
                  ),
                ),
              ),
              const SizedBox(height: 40),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final Map<String, int> counts;
  final String selected;
  final ValueChanged<String> onSelect;
  final VoidCallback onJoin;
  final VoidCallback onHelp;

  const _Header({
    required this.counts,
    required this.selected,
    required this.onSelect,
    required this.onJoin,
    required this.onHelp,
  });

  @override
  Widget build(BuildContext context) {
    const labels = {'active': 'Activos', 'lobby': 'Esperando', 'finished': 'Terminados'};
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
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 86),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          tr('Duelos'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                      _RoundIconButton(
                        icon: Icons.help_outline_rounded,
                        tooltip: tr('¿Cómo funciona?'),
                        onPressed: onHelp,
                      ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        icon: Icons.group_add_outlined,
                        tooltip: tr('Unirme con código'),
                        onPressed: onJoin,
                      ),

                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in labels.entries)
                        _FilterPill(
                          label: '${e.value} · ${counts[e.key] ?? 0}',
                          selected: selected == e.key,
                          onTap: () => onSelect(e.key),
                        ),
                    ],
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

class _RoundIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  const _RoundIconButton({required this.icon, required this.tooltip, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.14),
        foregroundColor: Colors.white,
        fixedSize: const Size(44, 44),
      ),
      icon: Icon(icon, size: 21),
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _FilterPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.white : Colors.white.withValues(alpha: 0.14),
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppColors.aubergine : Colors.white,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }
}

class _WhiteBox extends StatelessWidget {
  final Widget child;
  const _WhiteBox({required this.child});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [
            BoxShadow(color: Color(0x292A1533), blurRadius: 40, offset: Offset(0, 16)),
          ],
        ),
        child: child,
      );
}

class _ActiveDuelCard extends StatelessWidget {
  final FoodList duel;
  final VoidCallback onTap;
  const _ActiveDuelCard({required this.duel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = duel;
    final time = d.endMode == 'date' && d.endsAt != null
        ? fmtTimeLeft(d.endsAt!).replaceFirst('quedan ', '').replaceFirst('queda ', '')
        : '${d.perPerson} por cabeza';
    final members = d.memberIds.take(5).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(28),
        elevation: 0,
        shadowColor: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(28),
          onTap: onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(color: Color(0x292A1533), blurRadius: 40, offset: Offset(0, 16)),
              ],
              color: AppColors.surface,
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      height: 40,
                      width: 40.0 + (members.length - 1) * 28,
                      child: Stack(
                        children: [
                          for (var i = 0; i < members.length; i++)
                            Positioned(
                              left: i * 28.0,
                              child: Container(
                                padding: const EdgeInsets.all(2.5),
                                decoration: const BoxDecoration(
                                    color: Colors.white, shape: BoxShape.circle),
                                child: UserAvatar(
                                    uid: members[i], name: d.alias(members[i]), radius: 17.5),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.mintSoft,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(time,
                          style: TextStyle(
                              color: AppColors.mintInk,
                              fontWeight: FontWeight.w600,
                              fontSize: 13)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(d.name,
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w800, height: 1.15)),
                const SizedBox(height: 4),
                Text(d.members.values.join(tr(' vs ')),
                    style: TextStyle(color: AppColors.muted)),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _InfoTile(
                        label: tr('Premio'),
                        value: d.prize.isEmpty ? tr('La gloria') : d.prize,
                        background: AppColors.peachSoft,
                        labelColor: AppColors.peachInk,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _InfoTile(
                        label: d.endMode == 'date' ? tr('Termina') : tr('Sitios'),
                        value: d.endMode == 'date'
                            ? fmtDate(d.endsAt)
                            : trf('{0} cada uno', [d.perPerson]),
                        background: AppColors.lavender,
                        labelColor: AppColors.lavenderInk,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                FilledButton(onPressed: onTap, child: Text(tr('Abrir duelo'))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;
  final Color background;
  final Color labelColor;
  const _InfoTile({
    required this.label,
    required this.value,
    required this.background,
    required this.labelColor,
  });

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: labelColor)),
            const SizedBox(height: 2),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      );
}

class _CompactDuelTile extends StatelessWidget {
  final FoodList duel;
  final VoidCallback onTap;
  const _CompactDuelTile({required this.duel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final d = duel;
    final lobby = d.isLobby;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Ink(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.border),
              boxShadow: const [
                BoxShadow(color: Color(0x142A1533), blurRadius: 24, offset: Offset(0, 8)),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: lobby ? AppColors.lavender : AppColors.peachSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    lobby ? Icons.schedule_rounded : Icons.emoji_events_outlined,
                    color: lobby ? AppColors.aubergineSoft : Color(0xFFB4532A),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(d.name,
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16)),
                      Text(
                        lobby
                            ? trf('Esperando · {0} de 10 · {1}', [d.memberIds.length, d.inviteCode])
                            : tr('Terminado · ver resultados'),
                        style: TextStyle(fontSize: 13, color: AppColors.muted),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyDuels extends StatelessWidget {
  final VoidCallback onCreate;
  final VoidCallback onJoin;
  const _EmptyDuels({required this.onCreate, required this.onJoin});

  @override
  Widget build(BuildContext context) {
    return _WhiteBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.peachSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(Icons.restaurant_menu_rounded,
                size: 32, color: Color(0xFFB4532A)),
          ),
          const SizedBox(height: 16),
          Text(tr('Aún no tienes duelos'),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            tr('Reta a tu pareja o a tus amigos: cada uno propone restaurantes, '
            'todos los puntuáis en secreto y al final se ve quién elige mejor.'),
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 18),
          FilledButton(onPressed: onCreate, child: Text(tr('Crear mi primer duelo'))),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: onJoin, child: Text(tr('Tengo un código'))),
        ],
      ),
    );
  }
}

void showHowItWorks(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('¿Cómo funciona un duelo?'),
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            SizedBox(height: 12),
            _Step('1', tr('Crea el duelo'),
                tr('Elige cuándo termina (por tiempo o por nº de restaurantes por persona), qué apartados se puntúan y el premio para el ganador.')),
            _Step('2', tr('Invita'),
                tr('Comparte el código. Pueden jugar hasta 10 personas. Cuando estéis todos, quien lo creó lo empieza.')),
            _Step('3', tr('Proponed y id juntos'),
                tr('Cada uno propone sus restaurantes. Vais todos juntos y cada uno puntúa en secreto de 0 a 5 estrellas (con medias) o "No aplica".')),
            _Step('4', tr('Resultados'),
                tr('Al terminar se calcula la media por apartado y la total. Gana quien tenga mejor nota según la regla elegida, y hay premios de broma: el más agarrado, el Lobo de Wall Street…')),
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
          CircleAvatar(
            radius: 15,
            backgroundColor: AppColors.peach,
            foregroundColor: AppColors.aubergine,
            child: Text(n, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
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

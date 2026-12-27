import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../services/notify.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// "Cuadrar el día": cada uno marca en un calendario cuándo puede comer o cenar, cada
/// persona en su color. Cuando todos pueden el mismo día y comida hay "match", y la app
/// propone avisar a todos para reservar (reservar es con el restaurante, no aquí).
class AvailabilityScreen extends StatefulWidget {
  final FoodList list;
  const AvailabilityScreen({super.key, required this.list});

  @override
  State<AvailabilityScreen> createState() => _AvailabilityScreenState();
}

const _palette = [
  Color(0xFF7A3B6E), Color(0xFFE88A6A), Color(0xFF2FA084), Color(0xFF3D7BD9), Color(0xFFE0A526),
  Color(0xFFB4532A), Color(0xFF8E6BD4), Color(0xFFD6336C), Color(0xFF4C9F38), Color(0xFF5B4766),
];

class _AvailabilityScreenState extends State<AvailabilityScreen> {
  FoodList get l => widget.list;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      Db.listRef(l.id).collection('availability').snapshots();
  Set<String> _mine = {};
  bool _loaded = false;
  bool _saving = false;

  List<String> get _people => l.isDuel ? l.activeIds : l.memberIds;
  Color _color(String uid) => _palette[l.memberIds.indexOf(uid).clamp(0, 99) % _palette.length];

  static String _key(DateTime d, String meal) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}|$meal';

  Future<void> _toggle(String key) async {
    setState(() => _mine.contains(key) ? _mine.remove(key) : _mine.add(key));
    setState(() => _saving = true);
    try {
      final today = _key(DateTime.now(), 'C').split('|').first;
      final keep = _mine.where((k) => k.split('|').first.compareTo(today) >= 0).toList()..sort();
      await Db.listRef(l.id).collection('availability').doc(Db.uid).set({
        'slots': keep.take(120).toList(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _notifyMatch(String key) async {
    final parts = key.split('|');
    final d = DateTime.parse(parts.first);
    final meal = parts[1] == 'C' ? tr('a comer') : tr('a cenar');
    final day = MaterialLocalizations.of(context).formatFullDate(d);
    final a = await Notify.myAlias();
    await Notify.send(
      l.memberIds,
      l.isDuel ? 'duel_update' : 'list_added',
      tr('📅 ¡Tenéis día!'),
      '$a: todos podéis el $day $meal. ¡Reservad ya!',
      link: '${l.isDuel ? 'duel' : 'list'}:${l.id}',
    );
    if (mounted) showSnack(context, tr('Aviso enviado. Ahora toca reservar 😉'));
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: now.weekday - 1));
    final days = [for (var i = 0; i < 35; i++) start.add(Duration(days: i))];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Cuadrar el día'))),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _stream,
        builder: (context, snap) {
          final byUser = <String, Set<String>>{};
          for (final d in snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[]) {
            byUser[d.id] = {for (final s in (d.data()['slots'] as List? ?? const [])) s.toString()};
          }
          if (!_loaded && snap.hasData) {
            _loaded = true;
            _mine = {...?byUser[Db.uid]};
          }
          byUser[Db.uid] = _mine;
          List<String> who(String key) => [for (final u in _people) if (byUser[u]?.contains(key) ?? false) u];
          final matches = <String>[
            for (final d in days)
              if (!d.isBefore(DateTime(now.year, now.month, now.day)))
                for (final m in ['C', 'N'])
                  if (_people.length >= 2 && who(_key(d, m)).length == _people.length) _key(d, m),
          ];
          final weekdays = MaterialLocalizations.of(context).narrowWeekdays;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
                children: [
                  Text(tr('Toca ☀️ si puedes comer o 🌙 si puedes cenar. Cada uno sale en su color.'),
                      style: TextStyle(color: AppColors.muted)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      for (final u in _people)
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Container(width: 12, height: 12, decoration: BoxDecoration(color: _color(u), shape: BoxShape.circle)),
                          const SizedBox(width: 4),
                          Text(u == Db.uid ? tr('Tú') : l.alias(u), style: const TextStyle(fontSize: 13)),
                        ]),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      for (var i = 0; i < 7; i++)
                        Expanded(
                          child: Center(
                            // narrowWeekdays empieza en domingo.
                            child: Text(weekdays[(i + 1) % 7],
                                style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.muted)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (var w = 0; w < 5; w++)
                    Row(
                      children: [
                        for (var i = 0; i < 7; i++)
                          Expanded(child: _dayCell(days[w * 7 + i], now, who, matches)),
                      ],
                    ),
                  const SizedBox(height: 14),
                  if (matches.isEmpty)
                    Card(
                      child: ListTile(
                        leading: const Text('🗓️', style: TextStyle(fontSize: 26)),
                        title: Text(tr('Aún no hay un día que os venga bien a todos')),
                        subtitle: Text(trf('Faltan por marcar: {0}', [
                          [for (final u in _people) if ((byUser[u] ?? const {}).isEmpty) (u == Db.uid ? tr('tú') : l.alias(u))].join(', ').ifEmpty(tr('nadie, seguid probando días'))
                        ])),
                      ),
                    )
                  else ...[
                    SectionTitle(tr('🎉 Días en los que podéis todos')),
                    for (final k in matches.take(6))
                      Card(
                        color: AppColors.mintSoft,
                        child: ListTile(
                          leading: Text(k.endsWith('C') ? '☀️' : '🌙', style: const TextStyle(fontSize: 24)),
                          title: Text(
                            '${MaterialLocalizations.of(context).formatFullDate(DateTime.parse(k.split('|').first))} · '
                            '${k.endsWith('C') ? tr('comida') : tr('cena')}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () => _notifyMatch(k),
                            child: Text(tr('Avisar')),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                      child: Text(tr('"Avisar" manda un aviso a todos para que reservéis. La reserva se hace con el restaurante.'),
                          style: TextStyle(fontSize: 12, color: AppColors.muted)),
                    ),
                  ],
                  if (_saving)
                    const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _dayCell(DateTime d, DateTime now, List<String> Function(String) who, List<String> matches) {
    final past = d.isBefore(DateTime(now.year, now.month, now.day));
    final today = d.year == now.year && d.month == now.month && d.day == now.day;
    Widget half(String meal) {
      final key = _key(d, meal);
      final mine = _mine.contains(key);
      final people = who(key);
      final match = matches.contains(key);
      return InkWell(
        onTap: past ? null : () => _toggle(key),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 30,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: match ? AppColors.mintSoft : (mine ? AppColors.peachSoft : AppColors.lavender.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: match ? AppColors.mintInk : (mine ? AppColors.peach : Colors.transparent), width: match ? 2 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(meal == 'C' ? '☀️' : '🌙', style: TextStyle(fontSize: 11, color: past ? Colors.grey : null)),
              const SizedBox(width: 2),
              Flexible(
                child: Wrap(
                  spacing: 1,
                  runSpacing: 1,
                  children: [
                    for (final u in people.take(4))
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: _color(u), shape: BoxShape.circle)),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Opacity(
      opacity: past ? 0.35 : 1,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: Column(
          children: [
            Text('${d.day}',
                style: TextStyle(
                    fontWeight: today ? FontWeight.w900 : FontWeight.w600,
                    color: today ? AppColors.peachInk : null)),
            half('C'),
            half('N'),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Botón para abrir "Cuadrar el día" desde un duelo o una lista.
class AvailabilityButton extends StatelessWidget {
  final FoodList list;
  const AvailabilityButton({super.key, required this.list});

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => AvailabilityScreen(list: list))),
        icon: const Icon(Icons.calendar_month_rounded),
        label: Text(tr('Cuadrar el día')),
      );
}

/// Avatares pequeños (para reutilizar en otras vistas).
class MiniFaces extends StatelessWidget {
  final FoodList list;
  final List<String> uids;
  const MiniFaces({super.key, required this.list, required this.uids});

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [for (final u in uids.take(5)) UserAvatar(uid: u, name: list.alias(u), radius: 10)],
      );
}

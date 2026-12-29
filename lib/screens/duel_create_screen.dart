import 'package:flutter/material.dart';

import '../services/affiliates.dart';
import '../models/category.dart';
import '../models/food_list.dart';
import '../models/profile.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/friend_picker.dart';
import 'duel_express.dart';
import 'duel_screen.dart';
import '../theme.dart';
import '../l10n/i18n.dart';

class DuelCreateScreen extends StatefulWidget {
  /// Amigos ya elegidos (p. ej. al retar desde la ficha de un amigo).
  final List<String> initialInvites;

  /// Revancha cambiando las reglas: el formulario sale relleno con las del duelo anterior.
  final FoodList? rematchOf;
  const DuelCreateScreen({super.key, this.initialInvites = const [], this.rematchOf});

  @override
  State<DuelCreateScreen> createState() => _DuelCreateScreenState();
}

class _DuelCreateScreenState extends State<DuelCreateScreen> {
  final _name = TextEditingController();
  final _prize = TextEditingController();
  final _custom = TextEditingController();

  String _endMode = 'date';
  int _days = 30;
  DateTime? _customEnd;
  int _perPerson = 3;
  String _winBy = 'others';
  final Set<String> _selected = {for (final c in defaultCategories) c.id};
  final List<RatingCategory> _customCats = [];
  bool _busy = false;
  late final Set<String> _invites = {
    ...widget.initialInvites,
    if (widget.rematchOf != null) ...Db.rematchRivals(widget.rematchOf!),
  };

  @override
  void initState() {
    super.initState();
    final r = widget.rematchOf;
    if (r == null) return;
    _name.text = Db.rematchName(r);
    _prize.text = r.prize;
    _endMode = r.endMode;
    _days = r.durationDays;
    _perPerson = r.perPerson;
    _winBy = r.winBy;
    final stock = {for (final c in defaultCategories) c.id};
    _selected
      ..clear()
      ..addAll(r.categories.where((c) => stock.contains(c.id)).map((c) => c.id));
    _customCats.addAll(r.categories.where((c) => !stock.contains(c.id)));
    if (![7, 14, 30, 90].contains(_days)) {
      _customEnd = DateTime.now().add(Duration(days: _days));
    }
  }
  late final Future<List<UserProfile>> _friends = _loadFriends();

  Future<List<UserProfile>> _loadFriends() async {
    final uids = await Db.friendUids();
    final profiles = await Future.wait(uids.map(ProfileCache.get));
    final list = profiles.whereType<UserProfile>().toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));
    return list;
  }

  static const _names = [
    'La Batalla del Brunch', 'Operación Croqueta', 'Guerra de Bravas', 'El Clásico de las Tapas',
    'Duelo al Sol (de terraza)', 'Masterchef de Barrio', 'La Liga del Vermú', 'Juego de Tronchos',
    'Hamburguesas y Venganza', 'El Gran Pique', 'Misión Ramen', 'Tortilla: con o sin',
  ];

  String _randomName() {
    final list = [..._names]..shuffle();
    return list.firstWhere((n) => n != _name.text, orElse: () => list.first);
  }

  static const _presets = [(7, '1 semana'), (14, '2 semanas'), (30, '1 mes'), (90, '3 meses')];
  static const _prizeIdeas = ['Una cena', 'Unas copas', 'Un cine', 'Un brunch', 'Elegir el próximo sitio'];

  @override
  void dispose() {
    _name.dispose();
    _prize.dispose();
    _custom.dispose();
    super.dispose();
  }

  Future<void> _pickEnd() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _customEnd ?? now.add(const Duration(days: 30)),
      firstDate: now.add(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (d == null) return;
    setState(() {
      _customEnd = d;
      _days = DateTime(d.year, d.month, d.day)
          .difference(DateTime(now.year, now.month, now.day))
          .inDays
          .clamp(1, 365)
          .toInt();
    });
  }

  void _addCustom() {
    final name = _custom.text.trim();
    if (name.isEmpty) return;
    if (_customCats.length + _selected.length >= 15) {
      showSnack(context, tr('Máximo 15 apartados.'));
      return;
    }
    setState(() {
      _customCats.add(RatingCategory('c${DateTime.now().millisecondsSinceEpoch}', name));
      _custom.clear();
    });
  }

  List<RatingCategory> get _categories => [
        ...defaultCategories.where((c) => _selected.contains(c.id)),
        ..._customCats,
      ];

  Future<void> _create() async {
    final name = _name.text.trim();
    final cats = _categories;
    if (name.isEmpty) {
      showSnack(context, tr('Ponle un nombre al duelo.'));
      return;
    }
    if (cats.isEmpty) {
      showSnack(context, tr('Elige al menos un apartado para puntuar.'));
      return;
    }
    if (cats.length < 3) {
      final ok = await confirmDialog(
        context,
        title: 'Solo ${cats.length} apartado${cats.length == 1 ? '' : 's'}',
        message: 'Se puntuará únicamente: ${cats.map((c) => c.label).join(', ')}. '
            '¿Seguro que no quieres más?',
        confirm: tr('Sí, crear'),
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final id = await Db.createList(type: 'duel', name: name, extra: {
        'status': 'lobby',
        'endMode': _endMode,
        'durationDays': _days,
        'perPerson': _perPerson,
        'categories': cats.map((c) => c.toMap()).toList(),
        'prize': _prize.text.trim(),
        'winBy': _winBy,
        if (_invites.isNotEmpty) 'invitedIds': _invites.toList(),
        if (widget.rematchOf != null) 'rematchOf': widget.rematchOf!.id,
      });
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => DuelScreen(listId: id)),
      );
    } catch (e) {
      if (mounted) {
        showSnack(context, trf('No se pudo crear: {0}', [e]));
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text(widget.rematchOf != null ? tr('Revancha: cambia las reglas') : tr('Nuevo duelo'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              // Atajo discreto al duelo exprés.
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Text('⚡', style: TextStyle(fontSize: 18)),
                  label: Text(tr('¿Con prisa? Mejor un duelo exprés')),
                  onPressed: () async {
                    final id = await expressDuelFlow(context, preselected: _invites.toList());
                    if (id != null && context.mounted) {
                      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => DuelScreen(listId: id)));
                    }
                  },
                ),
              ),
              TextField(
                controller: _name,
                maxLength: 60,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: tr('Nombre del duelo'),
                  hintText: tr('Duelo de otoño, Batalla de las hamburguesas…'),
                  suffixIcon: IconButton(
                    tooltip: tr('Nombre al azar'),
                    icon: const Text('🎲', style: TextStyle(fontSize: 20)),
                    onPressed: () => setState(() => _name.text = _randomName()),
                  ),
                ),
              ),

              SectionTitle(tr('¿Cuándo termina?')),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'date', label: Text(tr('Por tiempo')), icon: Icon(Icons.timer_outlined)),
                  ButtonSegment(value: 'count', label: Text(tr('Por nº de sitios')), icon: Icon(Icons.restaurant)),
                ],
                selected: {_endMode},
                onSelectionChanged: (s) => setState(() => _endMode = s.first),
              ),
              const SizedBox(height: 12),
              if (_endMode == 'date') ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final p in _presets)
                      ChoiceChip(
                        label: Text(p.$2),
                        selected: _customEnd == null && _days == p.$1,
                        onSelected: (_) => setState(() {
                          _customEnd = null;
                          _days = p.$1;
                        }),
                      ),
                    ChoiceChip(
                      avatar: const Icon(Icons.event, size: 18),
                      label: Text(_customEnd == null ? tr('Otra fecha') : trf('Hasta el {0}', [fmtDate(_customEnd)])),
                      selected: _customEnd != null,
                      onSelected: (_) => _pickEnd(),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(trf('Durará {0} días desde que lo empecéis.', [_days]), style: small),
              ] else ...[
                Row(
                  children: [
                    Expanded(child: Text(tr('Restaurantes que propone cada uno'))),
                    IconButton.outlined(
                      onPressed: _perPerson > 1 ? () => setState(() => _perPerson--) : null,
                      icon: const Icon(Icons.remove),
                    ),
                    SizedBox(
                      width: 40,
                      child: Text('$_perPerson',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    ),
                    IconButton.outlined(
                      onPressed: _perPerson < 20 ? () => setState(() => _perPerson++) : null,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                Text(
                    tr('Termina cuando todos hayan propuesto los suyos y '
                    'cada restaurante tenga la nota de todos.'),
                    style: small),
              ],

              SectionTitle(tr('Apartados a puntuar')),
              Card(
                margin: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: AppColors.peach, width: 1.5),
                ),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  key: const PageStorageKey('duel-cats'),
                  leading: const Text('📋', style: TextStyle(fontSize: 22)),
                  title: Text(trf('{0} apartados marcados', [_categories.length]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                    _categories.isEmpty
                        ? tr('Toca para elegir qué se puntúa')
                        : _categories.map((c) => c.label).join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                  Text(
                      tr('Toca para marcar o desmarcar. Se puntúan de 0 a 5 estrellas y '
                      'siempre se podrá poner "No aplica".'),
                      style: small),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          trf('{0} marcados', [_categories.length]),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(
                            () => _selected.addAll(defaultCategories.map((c) => c.id))),
                        child: Text(tr('Marcar todos')),
                      ),
                      TextButton(
                        onPressed: () => setState(_selected.clear),
                        child: Text(tr('Quitar todos')),
                      ),
                    ],
                  ),
                  Card(
                    margin: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (final c in defaultCategories)
                          CheckboxListTile(
                            dense: true,
                            value: _selected.contains(c.id),
                            title: Text(c.label,
                                style: TextStyle(
                                    fontWeight: _selected.contains(c.id)
                                        ? FontWeight.w700
                                        : FontWeight.w400,
                                    color: _selected.contains(c.id)
                                        ? null
                                        : Theme.of(context).colorScheme.outline)),
                            subtitle: c.hintLabel == null ? null : Text(c.hintLabel!),
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                _selected.add(c.id);
                              } else {
                                _selected.remove(c.id);
                              }
                            }),
                          ),
                        for (final c in _customCats)
                          CheckboxListTile(
                            dense: true,
                            value: true,
                            title: Text(c.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text(tr('Apartado propio')),
                            controlAffinity: ListTileControlAffinity.leading,
                            secondary: IconButton(
                              tooltip: tr('Quitar'),
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () => setState(() => _customCats.remove(c)),
                            ),
                            onChanged: (_) => setState(() => _customCats.remove(c)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _custom,
                          maxLength: 30,
                          textCapitalization: TextCapitalization.sentences,
                          onSubmitted: (_) => _addCustom(),
                          decoration: InputDecoration(
                            labelText: tr('Añadir apartado propio'),
                            hintText: tr('Maridaje, Pan, Música…'),
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(onPressed: _addCustom, icon: const Icon(Icons.add)),
                    ],
                  ),
                  ],
                ),
              ),
              SectionTitle(tr('Rivales')),
              FutureBuilder<List<UserProfile>>(
                future: _friends,
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Padding(
                      padding: EdgeInsets.all(8),
                      child: LinearProgressIndicator(),
                    );
                  }
                  final friends = snap.data!;
                  if (friends.isEmpty) {
                    return Text(
                        tr('Aún no tienes amigos en la app. Podrás invitar con un código al crear el duelo.'),
                        style: small);
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr('Les llegará el reto en su Inicio. También podrás compartir un código.'),
                          style: small),
                      const SizedBox(height: 8),
                      FriendPicker(
                        friends: friends,
                        selected: _invites,
                        max: 9,
                        maxMessage: tr('Máximo 10 personas por duelo.'),
                        onChanged: () => setState(() {}),
                      ),
                    ],
                  );
                },
              ),

              SectionTitle(tr('Premio para el ganador')),
              TextField(
                controller: _prize,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: tr('¿Qué se lleva quien gane?'),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final idea in _prizeIdeas)
                    ActionChip(
                      label: Text(idea),
                      onPressed: () => setState(() => _prize.text = idea),
                    ),
                ],
              ),

              SectionTitle(tr('¿Qué nota decide el ganador?')),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'others', label: Text(tr('La de los demás'))),
                  ButtonSegment(value: 'all', label: Text(tr('La total'))),
                ],
                selected: {_winBy},
                onSelectionChanged: (s) => setState(() => _winBy = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                _winBy == 'others'
                    ? tr('Solo cuentan las notas que los demás ponen a tus restaurantes (las tuyas no).')
                    : tr('Cuentan todas las notas, incluida la que te pones a ti mismo.'),
                style: small,
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                onPressed: _busy ? null : _create,
                icon: const Icon(Icons.sports_mma),
                label: Text(tr('Crear duelo')),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Después compartirás un código para que se unan. '
                'Las condiciones no se pueden cambiar una vez empezado.'),
                textAlign: TextAlign.center,
                style: small,
              ),
              PartnerBlock(
                title: tr('🎁 ¿Un premio de verdad?'),
                note: tr('Lo regala quien pierda. Enlaces de socios: DuelsEat puede llevarse una comisión, sin coste para ti.'),
                kind: 'prize',
                items: () => Affiliates.prizes,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

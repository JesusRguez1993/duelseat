import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/duel_scoring.dart';
import '../models/food_list.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/invite_card.dart';
import 'duel_results_screen.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';
import '../l10n/i18n.dart';

class DuelScreen extends StatefulWidget {
  final String listId;
  const DuelScreen({super.key, required this.listId});

  @override
  State<DuelScreen> createState() => _DuelScreenState();
}

class _DuelScreenState extends State<DuelScreen> {
  late final Stream<FoodList?> _list = Db.listStream(widget.listId);
  late final Stream<List<Restaurant>> _restaurants =
      Db.listRestaurantsStream(widget.listId);
  late final Stream<List<Rating>> _myRatings = Db.myListRatingsStream(widget.listId);
  List<Restaurant> _myPlaces = const [];
  StreamSubscription<List<Restaurant>>? _mySub;

  @override
  void initState() {
    super.initState();
    _mySub = Db.myRestaurantsStream().listen((v) {
      if (mounted) setState(() => _myPlaces = v);
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _mySub?.cancel();
    super.dispose();
  }

  /// Si ya has estado en ese sitio (en Mis sitios), "Ya has ido · tu nota 4,2".
  String? _alreadyBeen(Restaurant r) {
    final n = CatalogService.normalize(r.name);
    for (final m in _myPlaces) {
      final same = (r.osmId.isNotEmpty && m.osmId == r.osmId) || CatalogService.normalize(m.name) == n;
      if (same && m.visited) {
        final avg = m.average;
        return '👀 Ya has ido${m.visitCount > 1 ? ' ${m.visitCount} veces' : ''}'
            '${avg != null ? ' · tu nota ${fmtScore(avg)}' : ''}';
      }
    }
    return null;
  }
  bool _finishing = false;

  // ------------------------------------------------------------- Acciones

  /// Cierra el duelo si ya se ha cumplido la condición de fin.
  void _maybeFinish(FoodList l, List<Restaurant> rs) {
    if (_finishing || !l.isActive) return;
    // Por fecha: además de cumplir la fecha, tienen que haber puntuado todos
    // (o haber pasado 7 días de gracia; ese cierre lo hace el servidor).
    final allRated = rs.isNotEmpty && rs.every((r) => l.memberIds.every(r.ratedBy.contains));
    final done = l.endMode == 'date'
        ? l.timeExpired && allRated
        : countModeComplete(
            members: l.memberIds,
            perPerson: l.perPerson,
            restaurants: rs
                .map((r) => ScoredRestaurant(r.id, r.proposedBy ?? '', r.ratedBy))
                .toList(),
          );
    if (!done) return;
    _finishing = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await Db.finishDuel(l.id);
      } catch (_) {
        // Puede fallar si el reloj del dispositivo va adelantado; se reintenta luego.
        Future.delayed(const Duration(seconds: 30), () => _finishing = false);
      }
    });
  }

  Future<void> _start(FoodList l) async {
    final ok = await confirmDialog(
      context,
      title: tr('¡Que empiece el duelo!'),
      message: trf('Sois {0}. Una vez empezado no podrá unirse nadie más ni cambiar las condiciones.', [l.memberIds.length]),
      confirm: tr('Empezar'),
    );
    if (!ok) return;
    try {
      await Db.startDuel(l);
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo empezar: {0}', [e]));
    }
  }

  Future<void> _propose(FoodList l) async {
    final draft = await Navigator.push<RestaurantDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantFormScreen(
          title: tr('Proponer restaurante'),
          askPlan: true,
          submitLabel: tr('Proponer'),
        ),
      ),
    );
    if (draft == null) return;
    final same = await Db.findInList(l.id, draft);
    if (same != null) {
      if (mounted) showSnack(context, trf('"{0}" ya está propuesto en este duelo.', [same.name]));
      return;
    }
    try {
      final id = await Db.addListRestaurant(l.id, draft, visited: false);
      if (!mounted) return;
      if (draft.plan != 'visited') {
        showSnack(context, tr('Propuesto 👌 Podréis puntuarlo cuando vayáis.'));
        return;
      }
      final rateNow = await confirmDialog(
        context,
        title: tr('Propuesto 👌'),
        message: tr('¿Quieres puntuarlo ya? Tu nota es secreta hasta el final.'),
        confirm: tr('Puntuar'),
      );
      if (rateNow && mounted) {
        await _rate(l, Restaurant(id: id, name: draft.name, proposedBy: Db.uid), null);
      }
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo proponer: {0}', [e]));
    }
  }

  Future<void> _rate(FoodList l, Restaurant r, Rating? mine) async {
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: r.name,
          categories: l.categories,
          initial: mine?.scores,
          note: tr('🤫 Nadie verá tu nota. Solo cuenta para los resultados finales.'),
        ),
      ),
    );
    if (scores == null) return;
    try {
      await Db.saveListRating(l.id, r, scores);
      if (mounted) showSnack(context, tr('Nota guardada 🤫'));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar (¿ha terminado el duelo?): {0}', [e]));
    }
  }

  Future<void> _proposalSheet(FoodList l, Restaurant r, Rating? mine, bool isMine) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: r.address.isNotEmpty ? Text(r.address) : null,
            ),
            ListTile(
              leading: const Icon(Icons.star_outline_rounded),
              title: Text(mine == null ? tr('Puntuar') : tr('Cambiar mi nota')),
              onTap: () => Navigator.pop(ctx, 'rate'),
            ),
            if (r.plan != 'booked')
              ListTile(
                leading: const Icon(Icons.event_available_rounded),
                title: Text(tr('Ya está reservado')),
                subtitle: Text(tr('Con o sin fecha')),
                onTap: () => Navigator.pop(ctx, 'booked'),
              ),
            if (r.plan != 'visited')
              ListTile(
                leading: const Icon(Icons.check_circle_outline_rounded),
                title: Text(tr('Ya hemos ido')),
                onTap: () => Navigator.pop(ctx, 'visited'),
              ),
            if (r.plan != 'idea')
              ListTile(
                leading: const Icon(Icons.lightbulb_outline_rounded),
                title: Text(tr('Volver a "propuesta"')),
                onTap: () => Navigator.pop(ctx, 'idea'),
              ),
            if (isMine) ...[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(tr('Editar propuesta')),
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(tr('Retirar propuesta')),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            ],
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'rate':
        await _rate(l, r, mine);
      case 'edit' || 'delete':
        await _editOrDelete(l, r, action);
      case 'idea':
        await Db.setListPlan(l.id, r.id, 'idea');
      case 'booked' || 'visited':
        final now = DateTime.now();
        final booked = action == 'booked';
        final addDate = await confirmDialog(
          context,
          title: booked ? tr('¿Apuntáis la fecha?') : tr('¿Apuntáis cuándo fuisteis?'),
          message: tr('Es opcional.'),
          confirm: tr('Elegir fecha'),
          cancel: tr('Sin fecha'),
        );
        DateTime? date;
        if (addDate && mounted) {
          date = await showDatePicker(
            context: context,
            initialDate: now,
            firstDate: DateTime(now.year - 5),
            lastDate: booked ? DateTime(now.year + 2) : now,
          );
        }
        try {
          await Db.setListPlan(l.id, r.id, action, date: date);
        } catch (e) {
          if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
          return;
        }
        if (!booked && mine == null && mounted) {
          final rateNow = await confirmDialog(context,
              title: tr('¿Puntuáis ya?'), message: tr('Tu nota es secreta hasta el final.'), confirm: tr('Puntuar'));
          if (rateNow && mounted) await _rate(l, r, null);
        }
    }
  }

  Future<void> _editOrDelete(FoodList l, Restaurant r, String action) async {
    if (action == 'edit') {
      final draft = await Navigator.push<RestaurantDraft>(
        context,
        MaterialPageRoute(
          builder: (_) => RestaurantFormScreen(
              title: tr('Editar propuesta'), initial: r, askPlan: true),
        ),
      );
      if (draft != null) await Db.updateListRestaurant(l.id, r.id, draft.toMap());
    } else if (action == 'delete') {
      final ok = await confirmDialog(context,
          title: tr('Retirar propuesta'),
          message: trf('Se borrará "{0}" y todas sus notas.', [r.name]),
          confirm: tr('Retirar'),
          destructive: true);
      if (ok) await Db.deleteListRestaurant(l, r.id);
    }
  }

  Future<void> _menu(FoodList l, String action) async {
    switch (action) {
      case 'leave':
        final ok = await confirmDialog(context,
            title: tr('Salir del duelo'),
            message: trf('Dejarás de participar en "{0}".', [l.name]),
            confirm: tr('Salir'),
            destructive: true);
        if (!ok) return;
        await Db.leaveList(l.id);
        if (mounted) Navigator.pop(context);
        break;
      case 'delete':
        final ok = await confirmDialog(context,
            title: tr('Eliminar duelo'),
            message: trf('Se borrará "{0}" con todas sus propuestas y notas, para todos.', [l.name]),
            confirm: tr('Eliminar'),
            destructive: true);
        if (!ok) return;
        if (mounted) Navigator.pop(context);
        await Db.deleteList(l);
        break;
      case 'help':
        _showRules(l);
        break;
    }
  }

  void _showRules(FoodList l) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('Reglas de este duelo'),
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Text('• ${_endText(l)}'),
              Text('• Gana ${l.winBy == 'all' ? 'la mejor nota total (incluida la propia)' : 'la mejor nota puesta por los demás'}.'),
              Text(tr('• Hay que ir todos juntos a cada restaurante.')),
              Text(tr('• Cada uno puntúa en secreto. Al terminar solo se ven las medias, nunca las notas de cada uno.')),
              Text('• Apartados: ${l.categories.map((c) => c.label).join(', ')}.'),
              if (l.prize.isNotEmpty) Text(trf('• Premio: {0}.', [l.prize])),
            ],
          ),
        ),
      ),
    );
  }

  String _endText(FoodList l) {
    if (l.endMode == 'count') {
      return 'Cada participante propone ${l.perPerson} restaurante${l.perPerson == 1 ? '' : 's'}; termina cuando todos estén puntuados por todos.';
    }
    if (l.endsAt != null) {
      return 'Termina el ${fmtDate(l.endsAt)} (${fmtTimeLeft(l.endsAt!)}).';
    }
    return 'Durará ${l.durationDays} días desde que empiece.';
  }

  // ---------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FoodList?>(
      stream: _list,
      builder: (context, ls) {
        if (ls.hasError) return MessageScaffold(tr('No tienes acceso a este duelo.'));
        if (ls.connectionState == ConnectionState.waiting) {
          return const LoadingScaffold();
        }
        final l = ls.data;
        if (l == null) return const MessageScaffold('Este duelo ya no existe.');
        final me = Db.uid;
        return StreamBuilder<List<Restaurant>>(
          stream: _restaurants,
          builder: (context, rs) {
            final restaurants = rs.data ?? const <Restaurant>[];
            if (rs.hasData) _maybeFinish(l, restaurants);
            final mine = restaurants.where((r) => r.proposedBy == me).length;
            final canPropose =
                l.isActive && (l.endMode == 'date' || mine < l.perPerson);
            return Scaffold(
              appBar: AppBar(
                title: Text(l.name),
                actions: [
                  PopupMenuButton<String>(
                    onSelected: (a) => _menu(l, a),
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'help', child: Text(tr('Ver reglas'))),
                      if (l.ownerId != me && l.isLobby)
                        PopupMenuItem(value: 'leave', child: Text(tr('Salir del duelo'))),
                      if (l.ownerId == me)
                        PopupMenuItem(value: 'delete', child: Text(tr('Eliminar duelo'))),
                    ],
                  ),
                ],
              ),
              floatingActionButton: canPropose
                  ? FloatingActionButton.extended(
                      heroTag: 'fab-duel',
                      onPressed: () => _propose(l),
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: Text(tr('Proponer')),
                    )
                  : null,
              body: StreamBuilder<List<Rating>>(
                stream: _myRatings,
                builder: (context, rt) {
                  final myRatings = {
                    for (final x in rt.data ?? const <Rating>[]) x.restaurantId: x
                  };
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                        children: [
                          _header(l),
                          if (l.isLobby) ..._lobby(l, me),
                          if (l.isActive) ..._progress(l, restaurants),
                          if (l.isFinished) _finishedCard(l),
                          if (!l.isLobby) ...[
                            SectionTitle(trf('Restaurantes ({0})', [restaurants.length])),
                            if (restaurants.isEmpty)
                              EmptyState(
                                emoji: '🍽️',
                                title: tr('Aún no hay propuestas'),
                                message: l.isActive
                                    ? tr('Pulsa "Proponer" cuando hayáis ido a uno de tus sitios.')
                                    : tr('No se propuso ningún restaurante.'),
                                inList: true,
                              ),
                            for (final r in _sorted(restaurants))
                              _restaurantTile(l, r, myRatings[r.id], me),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  List<Restaurant> _sorted(List<Restaurant> rs) => [...rs]
    ..sort((a, b) => (b.visitedAt ?? b.createdAt ?? DateTime(2000))
        .compareTo(a.visitedAt ?? a.createdAt ?? DateTime(2000)));

  Widget _header(FoodList l) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (l.status) {
      'active' => ('🔥 En marcha', scheme.primary),
      'finished' => ('🏁 Terminado', scheme.tertiary),
      _ => ('⏳ Esperando participantes', scheme.secondary),
    };
    return Card(
      color: scheme.primaryContainer.withValues(alpha: 0.5),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
            const SizedBox(height: 8),
            Text(l.members.values.join(tr('  vs  ')),
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (l.prize.isNotEmpty)
              Text(trf('🏆 Premio: {0}', [l.prize]),
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            Text('⏱️ ${_endText(l)}'),
            Text('⚖️ Gana ${l.winBy == 'all' ? 'la mejor nota total' : 'la mejor nota de los demás'}'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in l.categories)
                  Chip(
                    label: Text(c.label, style: const TextStyle(fontSize: 12)),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _lobby(FoodList l, String me) {
    final isOwner = l.ownerId == me;
    return [
      InviteCard(
        code: l.inviteCode,
        text: tr('Compártelo para que se unan (máximo 10).'),
      ),
      SectionTitle(trf('Participantes ({0}/10)', [l.memberIds.length])),
      for (final uid in l.memberIds)
        Card(
          child: ListTile(
            leading: UserAvatar(uid: uid, name: l.alias(uid)),
            title: Text(l.alias(uid)),
            trailing: uid == l.ownerId ? Text(tr('Creador')) : null,
          ),
        ),
      if (l.invitedIds.isNotEmpty) ...[
        SectionTitle(trf('Retados, sin responder ({0})', [l.invitedIds.length])),
        for (final uid in l.invitedIds)
          Card(
            child: FutureBuilder<UserProfile?>(
              future: ProfileCache.get(uid),
              builder: (context, snap) => ListTile(
                leading: ProfileAvatar(profile: snap.data, name: snap.data?.alias ?? '?'),
                title: Text(snap.data?.alias ?? '…'),
                trailing: Text(tr('Pendiente')),
              ),
            ),
          ),
      ],
      const SizedBox(height: 8),
      if (isOwner)
        OutlinedButton.icon(
          onPressed: () async {
            final cats = await editCategories(context, l.categories);
            if (cats == null) return;
            await Db.listRef(l.id)
                .update({'categories': cats.map((c) => c.toMap()).toList()});
          },
          icon: const Icon(Icons.checklist_rounded),
          label: Text(trf('Cambiar apartados ({0})', [l.categories.length])),
        ),
      const SizedBox(height: 16),
      if (isOwner)
        FilledButton.icon(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          onPressed: l.memberIds.length >= 2 ? () => _start(l) : null,
          icon: const Icon(Icons.play_arrow_rounded),
          label: Text(l.memberIds.length >= 2
              ? tr('Empezar el duelo')
              : tr('Necesitas al menos un rival')),
        )
      else
        Text(
          trf('Esperando a que {0} empiece el duelo…', [l.alias(l.ownerId)]),
          textAlign: TextAlign.center,
        ),
    ];
  }

  List<Widget> _progress(FoodList l, List<Restaurant> rs) {
    return [
      SectionTitle(tr('Marcador de progreso')),
      Card(
        child: Column(
          children: [
            for (final uid in l.memberIds)
              ListTile(
                leading: UserAvatar(uid: uid, name: l.alias(uid)),
                title: Text(l.alias(uid)),
                subtitle: Text(_progressText(l, rs, uid)),
              ),
          ],
        ),
      ),
    ];
  }

  String _progressText(FoodList l, List<Restaurant> rs, String uid) {
    final proposed = rs.where((r) => r.proposedBy == uid).length;
    final toRate = rs.where((r) => !r.ratedBy.contains(uid)).length;
    final p = l.endMode == 'count'
        ? '$proposed/${l.perPerson} propuestos'
        : '$proposed propuesto${proposed == 1 ? '' : 's'}';
    return toRate == 0 ? '$p · todo puntuado ✅' : '$p · le faltan $toRate por puntuar';
  }

  Widget _finishedCard(FoodList l) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            const Text('🏁', style: TextStyle(fontSize: 48)),
            const SizedBox(height: 8),
            Text(tr('¡Duelo terminado!'),
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: scheme.onTertiaryContainer)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DuelResultsScreen(duel: l)),
              ),
              icon: const Icon(Icons.emoji_events),
              label: Text(tr('Ver resultados')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _restaurantTile(FoodList l, Restaurant r, Rating? mine, String me) {
    final scheme = Theme.of(context).colorScheme;
    final isMine = r.proposedBy == me;
    final plan = switch (r.plan) {
      'booked' => '📅 Reservado${r.bookedFor != null ? ' para el ${fmtDate(r.bookedFor)}' : ''}',
      'visited' => '✅ Ya fuisteis${r.visitedAt != null ? ' el ${fmtDate(r.visitedAt)}' : ''}',
      _ => '💡 Propuesta, sin reservar',
    };
    final been = _alreadyBeen(r);
    final sub = [
      'Propuesto por ${isMine ? 'ti' : l.alias(r.proposedBy ?? '')}',
      if (r.subtitle.isNotEmpty) r.subtitle,
    ].join(' · ') + (been != null ? '\n$been' : '');
    final status = '${r.ratedBy.length}/${l.memberIds.length} han puntuado';

    Widget trailing;
    if (l.isActive) {
      trailing = mine != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                ScoreBadge(mine.average),
                Text(tr('Tu nota'), style: TextStyle(fontSize: 11, color: scheme.outline)),
              ],
            )
          : FilledButton.tonal(
              onPressed: () => _rate(l, r, null),
              child: Text(tr('Puntuar')),
            );
    } else {
      trailing = ScoreBadge(mine?.average);
    }

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(trf('{0}\n{1}\n{2}', [plan, sub, status])),
        isThreeLine: true,
        onTap: l.isActive ? () => _proposalSheet(l, r, mine, isMine) : null,
        onLongPress: isMine && l.isActive
            ? () async {
                final action = await showModalBottomSheet<String>(
                  context: context,
                  showDragHandle: true,
                  builder: (ctx) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          leading: const Icon(Icons.edit_outlined),
                          title: Text(tr('Editar propuesta')),
                          onTap: () => Navigator.pop(ctx, 'edit'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.delete_outline),
                          title: Text(tr('Retirar propuesta')),
                          onTap: () => Navigator.pop(ctx, 'delete'),
                        ),
                      ],
                    ),
                  ),
                );
                if (action != null) await _editOrDelete(l, r, action);
              }
            : null,
        trailing: trailing,
      ),
    );
  }
}

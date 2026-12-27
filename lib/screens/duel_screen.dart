import 'dart:async';

import 'package:flutter/material.dart';

import '../logic/duel_scoring.dart';
import '../models/food_list.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../services/catalog_service.dart';
import '../services/db.dart';
import '../services/metrics.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/category_picker.dart';
import '../widgets/common.dart';
import '../widgets/invite_card.dart';
import 'availability_screen.dart';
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
    final players = l.activeIds;
    final allRated = rs.isNotEmpty && rs.every((r) => players.every(r.ratedBy.contains));
    final done = l.endMode == 'date'
        ? l.timeExpired && allRated
        : countModeComplete(
            members: players,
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
          pickFromMine: true,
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
        message: tr('¿Quieres puntuarlo ya? Nadie verá tu nota hasta el final.'),
        confirm: tr('Puntuar'),
      );
      if (rateNow && mounted) {
        await _rate(l, Restaurant(id: id, name: draft.name, proposedBy: Db.uid), null, askVisit: false);
      }
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo proponer: {0}', [e]));
    }
  }

  /// Antes de puntuar: ¿habéis ido todos? (no tiene sentido puntuar un sitio al que no
  /// ha ido todo el grupo). Si aún no estaba marcado como "Ya fuimos", se marca.
  Future<bool> _confirmWentTogether(FoodList l, Restaurant r) async {
    if (r.plan == 'visited') return true;
    final players = l.activeIds.length;
    final answer = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(trf('¿Habéis ido todos a {0}?', [r.name]),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(players <= 2
                  ? tr('En un duelo se puntúa después de ir juntos.')
                  : trf('En un duelo se puntúa después de ir juntos los {0}.', [players])),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.pop(ctx, 'yes'),
                icon: const Icon(Icons.groups_rounded),
                label: Text(tr('Sí, fuimos todos')),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.pop(ctx, 'booked'),
                icon: const Icon(Icons.event_available_rounded),
                label: Text(tr('Aún no, pero ya está reservado')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'no'),
                child: Text(tr('Todavía no hemos ido')),
              ),
            ],
          ),
        ),
      ),
    );
    if (answer == null || answer == 'no') return false;
    try {
      await Db.setListPlan(l.id, r.id, answer == 'yes' ? 'visited' : 'booked',
          date: answer == 'yes' ? DateTime.now() : null);
    } catch (_) {}
    if (answer == 'booked' && mounted) {
      showSnack(context, tr('Apuntado como reservado. Podréis puntuar cuando vayáis 📅'));
    }
    return answer == 'yes';
  }

  Future<void> _rate(FoodList l, Restaurant r, Rating? mine, {bool askVisit = true}) async {
    if (mine == null && askVisit && !await _confirmWentTogether(l, r)) return;
    if (!mounted) return;
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: r.name,
          categories: l.categories,
          initial: mine?.scores,
          note: tr('🤫 Nadie verá tu nota hasta que termine el duelo. Entonces se desvelan todas.'),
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
              title: tr('¿Puntuáis ya?'), message: tr('Nadie verá tu nota hasta el final.'), confirm: tr('Puntuar'));
          if (rateNow && mounted) await _rate(l, r, null, askVisit: false);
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
      case 'retire':
        final ok = await confirmDialog(context,
            title: tr('Retirarme del duelo'),
            message: tr('Dejarás de competir: ya no tendrás que proponer ni puntuar y no '
                'entrarás en la clasificación. Seguirás viendo el duelo y los resultados.'),
            confirm: tr('Me retiro'),
            destructive: true);
        if (!ok) return;
        try {
          await Db.retireFromDuel(l);
          Metrics.log(Ev.duelAction, {'a': 'retire'});
        } catch (e) {
          if (mounted) showSnack(context, trf('No se pudo: {0}', [e]));
        }
        break;
      case 'finish':
        final ok = await confirmDialog(context,
            title: tr('Terminar con lo que hay'),
            message: tr('El duelo se cierra ya y los resultados salen con las notas que haya. '
                'Nadie podrá proponer ni puntuar más.'),
            confirm: tr('Terminar ya'),
            destructive: true);
        if (!ok) return;
        try {
          await Db.finishDuelNow(l);
          Metrics.log(Ev.duelAction, {'a': 'finish_now'});
        } catch (e) {
          if (mounted) showSnack(context, trf('No se pudo: {0}', [e]));
        }
        break;
      case 'kick':
        await _kick(l);
        break;
    }
  }

  Future<void> _kick(FoodList l) async {
    final others = [for (final u in l.memberIds) if (u != l.ownerId && !l.isRetired(u)) u];
    if (others.isEmpty) {
      showSnack(context, tr('No hay nadie a quien sacar.'));
      return;
    }
    final who = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr('¿A quién sacas del duelo?'),
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: Text(l.isLobby
                  ? tr('Saldrá del duelo.')
                  : tr('Dejará de competir; lo que haya puntuado no cuenta para ganar.')),
            ),
            for (final u in others)
              ListTile(
                leading: UserAvatar(uid: u, name: l.alias(u)),
                title: Text(l.alias(u)),
                onTap: () => Navigator.pop(ctx, u),
              ),
          ],
        ),
      ),
    );
    if (who == null || !mounted) return;
    final ok = await confirmDialog(context,
        title: trf('Sacar a {0}', [l.alias(who)]),
        message: tr('Le llegará un aviso. No se puede deshacer.'),
        confirm: tr('Sacar'),
        destructive: true);
    if (!ok) return;
    try {
      await Db.kickFromDuel(l, who);
      Metrics.log(Ev.duelAction, {'a': 'kick'});
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo: {0}', [e]));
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
              Text(tr('• Cada uno puntúa en secreto. Al terminar se desvelan todas las notas: quién puntuó qué a quién.')),
              if (l.express) Text(tr('• Duelo exprés: un sitio por persona y cuatro apartados.')),
              Text(tr('• Si alguien no puede seguir, puede retirarse. El creador puede terminar el duelo con lo que haya.')),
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
            final canPropose = l.isActive &&
                !l.isRetired(me) &&
                (l.endMode == 'date' || mine < l.perPerson);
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
                      if (l.isActive && !l.isRetired(me) && l.activeIds.length > 1)
                        PopupMenuItem(value: 'retire', child: Text(tr('Me retiro'))),
                      if (l.ownerId == me && !l.isFinished && l.memberIds.length > 1)
                        PopupMenuItem(value: 'kick', child: Text(tr('Sacar a alguien'))),
                      if (l.ownerId == me && l.isActive)
                        PopupMenuItem(value: 'finish', child: Text(tr('Terminar con lo que hay'))),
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
                          if (!l.isFinished)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: AvailabilityButton(list: l),
                            ),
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
    final (label, emoji) = switch (l.status) {
      'active' => (tr('En marcha'), '🔥'),
      'finished' => (tr('Terminado'), '🏁'),
      _ => (tr('Calentando motores'), '⏳'),
    };
    final players = l.isLobby ? l.memberIds : l.activeIds;
    final white = Colors.white;
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.aubergine, Color(0xFF7A3B6E), Color(0xFFE88A6A)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _pill('$emoji $label'),
              if (l.express) ...[const SizedBox(width: 6), _pill(tr('⚡ Exprés'))],
              const Spacer(),
              if (l.isActive && l.endMode == 'date' && l.endsAt != null)
                _pill('⏱️ ${fmtTimeLeft(l.endsAt!)}'),
              if (l.isActive && l.endMode == 'count')
                _pill(trf('🎯 {0} por cabeza', [l.perPerson])),
            ],
          ),
          const SizedBox(height: 14),
          _versus(l, players),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (l.prize.isNotEmpty) _pill(trf('🏆 {0}', [l.prize]), strong: true),
              _pill(l.winBy == 'all' ? tr('⚖️ Cuenta la nota total') : tr('⚖️ Cuentan las notas de los demás')),
              _pill(trf('📝 {0} apartados', [l.categories.length])),
            ],
          ),
          if (l.isLobby || l.isFinished) ...[
            const SizedBox(height: 8),
            Text('⏱️ ${_endText(l)}', style: TextStyle(color: white.withValues(alpha: 0.9), fontSize: 13)),
          ],
        ],
      ),
    );
  }

  Widget _pill(String text, {bool strong = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: strong ? 0.28 : 0.16),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text,
            style: TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600)),
      );

  /// Caras de los participantes enfrentadas con un "VS" en medio.
  Widget _versus(FoodList l, List<String> players) {
    Widget face(String u) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(2.5),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              child: UserAvatar(uid: u, name: l.alias(u), radius: players.length > 4 ? 18 : 24),
            ),
            const SizedBox(height: 4),
            SizedBox(
              width: 70,
              child: Text(l.alias(u),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
            ),
          ],
        );
    if (players.length == 2) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          face(players[0]),
          const Text('VS',
              style: TextStyle(
                  color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic)),
          face(players[1]),
        ],
      );
    }
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 8,
      children: [for (final u in players) face(u)],
    );
  }

  List<Widget> _lobby(FoodList l, String me) {
    final isOwner = l.ownerId == me;
    return [
      InviteCard(
        code: l.inviteCode,
        name: l.name,
        text: tr('Al abrirlo entran directos al duelo (máximo 10 personas).'),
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

  /// Marcador: cómo va cada uno, con un toque de pique.
  List<Widget> _progress(FoodList l, List<Restaurant> rs) {
    final players = l.activeIds;
    final rated = {for (final u in players) u: rs.where((r) => r.ratedBy.contains(u)).length};
    final proposed = {for (final u in players) u: rs.where((r) => r.proposedBy == u).length};
    final total = rs.length;
    final maxProposed = proposed.values.fold<int>(0, (a, b) => a > b ? a : b);
    return [
      SectionTitle(tr('Marcador')),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final uid in players)
                _playerRow(l, uid, proposed[uid]!, rated[uid]!, total, maxProposed),
              for (final uid in l.retiredIds)
                Opacity(
                  opacity: 0.5,
                  child: ListTile(
                    dense: true,
                    leading: UserAvatar(uid: uid, name: l.alias(uid), radius: 16),
                    title: Text(l.alias(uid)),
                    subtitle: Text(l.kickedIds.contains(uid)
                        ? tr('Fuera del duelo (lo sacó el creador)')
                        : tr('Se retiró 🏳️')),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (_teaser(l, rs) case final t?)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Text(t, style: TextStyle(color: AppColors.muted, fontStyle: FontStyle.italic)),
        ),
    ];
  }

  Widget _playerRow(FoodList l, String uid, int proposed, int rated, int total, int maxProposed) {
    final needPropose = l.endMode == 'count' ? (l.perPerson - proposed).clamp(0, 99) : 0;
    final toRate = total - rated;
    final (tag, color) = switch (true) {
      _ when total > 0 && toRate == 0 && needPropose == 0 => (tr('✅ Al día'), AppColors.mintInk),
      _ when proposed == 0 => (tr('😴 Sin proponer'), AppColors.muted),
      _ when proposed == maxProposed && maxProposed > 0 => (tr('🔥 Lanzado'), AppColors.peachInk),
      _ => (trf('⏳ Le faltan {0}', [toRate + needPropose]), AppColors.muted),
    };
    final share = total == 0 ? 0.0 : rated / total;
    final parts = [
      l.endMode == 'count' ? '$proposed/${l.perPerson} ${tr('propuestos')}' : '$proposed ${tr('propuestos')}',
      '$rated/$total ${tr('puntuados')}',
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Row(
        children: [
          UserAvatar(uid: uid, name: l.alias(uid), radius: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(uid == Db.uid ? tr('Tú') : l.alias(uid),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                    Text(tag, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: color)),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: share,
                    minHeight: 7,
                    backgroundColor: AppColors.lavender,
                    color: share >= 1 ? AppColors.mint : AppColors.peach,
                  ),
                ),
                const SizedBox(height: 4),
                Text(parts.join(' · '), style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Una frase para picar (sin desvelar notas): quién va por delante en propuestas o
  /// quién tiene a todos esperando.
  String? _teaser(FoodList l, List<Restaurant> rs) {
    final players = l.activeIds;
    if (players.length < 2) return null;
    final waiting = <String>[
      for (final u in players)
        if (rs.any((r) => !r.ratedBy.contains(u) && r.plan == 'visited')) u
    ];
    if (waiting.length == 1) {
      return trf('👀 Todos esperan la nota de {0}…', [waiting.first == Db.uid ? tr('ti') : l.alias(waiting.first)]);
    }
    if (rs.isEmpty) return tr('🍽️ Nadie ha propuesto todavía. ¿Quién abre el fuego?');
    final none = [for (final u in players) if (!rs.any((r) => r.proposedBy == u)) u];
    if (none.length == 1 && none.first != Db.uid) {
      return trf('😏 {0} aún no ha propuesto nada. ¿Miedo?', [l.alias(none.first)]);
    }
    return null;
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
    final status = '${r.ratedBy.where(l.activeIds.contains).length}/${l.activeIds.length} han puntuado';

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

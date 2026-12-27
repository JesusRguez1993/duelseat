import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../models/food_list.dart';
import '../models/profile.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../widgets/invite_card.dart';
import '../widgets/community_score.dart';
import '../widgets/restaurant_contact.dart';
import 'availability_screen.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';
import '../l10n/i18n.dart';

/// Lista compartida. La lista es común; lo demás es de cada uno: cada persona marca si ha
/// ido o si quiere ir, y su nota se guarda también en sus sitios. Ir a un sitio no lo
/// quita de la lista.
class SharedListScreen extends StatefulWidget {
  final String listId;
  const SharedListScreen({super.key, required this.listId});

  @override
  State<SharedListScreen> createState() => _SharedListScreenState();
}

class _SharedListScreenState extends State<SharedListScreen> {
  late final Stream<FoodList?> _listStream = Db.listStream(widget.listId);
  late final Stream<List<Restaurant>> _restaurants = Db.listRestaurantsStream(widget.listId);
  late final Stream<List<Rating>> _ratings = Db.allListRatingsStream(widget.listId);

  /// 'all', 'want' (quiero ir), 'went' (he ido), 'todo' (aún no he ido).
  String _filter = 'all';

  Future<void> _add(FoodList l) async {
    final draft = await Navigator.push<RestaurantDraft>(
      context,
      MaterialPageRoute(
        builder: (_) => RestaurantFormScreen(
          title: trf('Añadir a "{0}"', [l.name]),
          pickFromMine: true,
          submitLabel: tr('Añadir'),
        ),
      ),
    );
    if (draft == null) return;
    final same = await Db.findInList(widget.listId, draft);
    if (same != null) {
      if (mounted) showSnack(context, trf('"{0}" ya está en esta lista.', [same.name]));
      return;
    }
    await Db.addListRestaurant(widget.listId, draft, visited: false);
  }

  Future<void> _rate(Restaurant r, Rating? mine) async {
    final scores = await Navigator.push<Map<String, double?>>(
      context,
      MaterialPageRoute(
        builder: (_) => RateScreen(
          restaurantName: r.name,
          categories: defaultCategories,
          initial: mine?.scores,
          note: tr('En las listas todos ven las notas. Tu nota se guarda también en tus sitios.'),
        ),
      ),
    );
    if (scores == null) return;
    try {
      await Db.saveListRating(widget.listId, r, scores);
      if (!r.visitedBy.contains(Db.uid)) await Db.toggleListTag(widget.listId, r, 'visitedBy', true);
      await Db.copyListVisitToMine(r, scores);
      if (mounted) showSnack(context, tr('Guardado. También está en tus Visitados ✅'));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    }
  }

  Future<void> _toggle(Restaurant r, String field, bool on) async {
    try {
      await Db.toggleListTag(widget.listId, r, field, on);
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
    }
  }

  void _actions(FoodList l, Restaurant r, List<Rating> ratings) {
    final me = Db.uid;
    final mine = ratings.where((x) => x.uid == me).firstOrNull;
    final canEdit = l.canEdit(me);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                subtitle: Text([
                  if (r.subtitle.isNotEmpty) r.subtitle,
                  trf('Añadido por {0}', [l.alias(r.proposedBy ?? '')]),
                  if (r.notes.isNotEmpty) r.notes,
                ].join('\n')),
              ),
              if (RestaurantContact.hasAny(r)) ...[
                const Divider(),
                RestaurantContact(r, source: 'shared_list'),
                CommunityScore(r.osmId),
              ],
              if (ratings.isNotEmpty) ...[
                const Divider(),
                for (final x in ratings)
                  ListTile(
                    dense: true,
                    leading: UserAvatar(uid: x.uid, name: l.alias(x.uid), radius: 14),
                    title: Text(x.uid == me ? tr('Tú') : l.alias(x.uid)),
                    trailing: ScoreBadge(x.average),
                  ),
              ],
              const Divider(),
              ListTile(
                leading: const Icon(Icons.star_outline_rounded),
                title: Text(mine == null ? tr('He ido: valorar') : tr('Cambiar mi valoración')),
                subtitle: Text(tr('Se guarda también en tus sitios')),
                onTap: () {
                  Navigator.pop(ctx);
                  _rate(r, mine);
                },
              ),
              SwitchListTile(
                secondary: const Text('💚', style: TextStyle(fontSize: 20)),
                title: Text(tr('Quiero ir')),
                value: r.wantBy.contains(me),
                onChanged: (v) {
                  Navigator.pop(ctx);
                  _toggle(r, 'wantBy', v);
                },
              ),
              SwitchListTile(
                secondary: const Text('✅', style: TextStyle(fontSize: 20)),
                title: Text(tr('He ido')),
                subtitle: Text(tr('Solo cambia para ti')),
                value: r.visitedBy.contains(me),
                onChanged: (v) {
                  Navigator.pop(ctx);
                  _toggle(r, 'visitedBy', v);
                },
              ),
              if (canEdit)
                ListTile(
                  leading: const Icon(Icons.edit_outlined),
                  title: Text(tr('Editar datos')),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final draft = await Navigator.push<RestaurantDraft>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RestaurantFormScreen(title: tr('Editar restaurante'), initial: r),
                      ),
                    );
                    if (draft != null) {
                      final data = draft.toMap()..remove('plan')..remove('visitedAt')..remove('bookedFor');
                      await Db.updateListRestaurant(widget.listId, r.id, data);
                    }
                  },
                ),
              if ((r.proposedBy == me && canEdit) || l.ownerId == me)
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: Text(tr('Quitar de la lista')),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final ok = await confirmDialog(context,
                        title: tr('Quitar de la lista'),
                        message: trf('¿Quitar "{0}" de la lista para todos?', [r.name]),
                        confirm: tr('Quitar'),
                        destructive: true);
                    if (ok) await Db.deleteListRestaurant(l, r.id);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ Miembros

  Future<void> _invite(FoodList l) async {
    final uids = await Db.friendUids();
    final profiles = (await Future.wait(uids.map(ProfileCache.get))).whereType<UserProfile>()
        .where((p) => !l.memberIds.contains(p.uid) && !l.invitedIds.contains(p.uid))
        .toList()
      ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));
    if (!mounted) return;
    final picked = <String>{};
    var asViewer = false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(trf('Invitar a "{0}"', [l.name]),
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 12),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, label: Text(tr('Puede editar')), icon: const Icon(Icons.edit_rounded)),
                      ButtonSegment(value: true, label: Text(tr('Solo ver')), icon: const Icon(Icons.visibility_outlined)),
                    ],
                    selected: {asViewer},
                    onSelectionChanged: (v) => set(() => asViewer = v.first),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    asViewer
                        ? tr('Verán la lista y podrán marcar lo suyo (he ido, quiero ir), pero no añadir ni quitar sitios.')
                        : tr('Podrán añadir sitios, editarlos y marcar lo suyo.'),
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                  const SizedBox(height: 12),
                  Text(tr('Amigos de la app'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  if (profiles.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(tr('No hay más amigos que invitar. Usa el enlace para gente de fuera.'),
                          style: TextStyle(color: AppColors.muted)),
                    ),
                  for (final p in profiles)
                    CheckboxListTile(
                      value: picked.contains(p.uid),
                      secondary: ProfileAvatar(profile: p, name: p.alias),
                      title: Text(p.alias),
                      onChanged: (v) => set(() => v == true ? picked.add(p.uid) : picked.remove(p.uid)),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: picked.isEmpty ? null : () => Navigator.pop(ctx, true),
                    child: Text(picked.isEmpty ? tr('Elige a quién invitar') : trf('Invitar ({0})', [picked.length])),
                  ),
                  const SizedBox(height: 16),
                  Text(tr('Gente que no está en la app'), style: const TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  InviteCard(
                    code: l.inviteCode,
                    duel: false,
                    name: l.name,
                    text: l.joinAsViewer
                        ? tr('Quien entre con el enlace podrá ver la lista (solo ver).')
                        : tr('Quien entre con el enlace podrá añadir y editar sitios.'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true || picked.isEmpty) return;
    try {
      await Db.inviteToList(l, picked.toList(), asViewer: asViewer);
      if (mounted) showSnack(context, tr('Invitación enviada 💌'));
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo invitar: {0}', [e]));
    }
  }

  void _members(FoodList l) {
    final me = Db.uid;
    final owner = l.ownerId == me;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(trf('Miembros ({0})', [l.memberIds.length]),
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              ),
              for (final u in l.memberIds)
                ListTile(
                  leading: UserAvatar(uid: u, name: l.alias(u)),
                  title: Text(u == me ? '${l.alias(u)} (${tr('tú')})' : l.alias(u)),
                  subtitle: Text(u == l.ownerId
                      ? tr('Creador')
                      : (l.isViewer(u) ? tr('Solo ver') : tr('Puede editar'))),
                  trailing: owner && u != me
                      ? PopupMenuButton<String>(
                          onSelected: (a) async {
                            Navigator.pop(ctx);
                            if (a == 'viewer' || a == 'editor') {
                              await Db.setListViewer(l, u, a == 'viewer');
                            } else if (a == 'remove') {
                              final ok = await confirmDialog(context,
                                  title: trf('Sacar a {0}', [l.alias(u)]),
                                  message: tr('Dejará de ver la lista.'),
                                  confirm: tr('Sacar'),
                                  destructive: true);
                              if (ok) await Db.removeFromList(l, u);
                            }
                          },
                          itemBuilder: (_) => [
                            if (l.isViewer(u))
                              PopupMenuItem(value: 'editor', child: Text(tr('Que pueda editar')))
                            else
                              PopupMenuItem(value: 'viewer', child: Text(tr('Que solo pueda ver'))),
                            PopupMenuItem(value: 'remove', child: Text(tr('Sacar de la lista'))),
                          ],
                        )
                      : null,
                ),
              if (l.invitedIds.isNotEmpty) ...[
                const Divider(),
                for (final u in l.invitedIds)
                  FutureBuilder<UserProfile?>(
                    future: ProfileCache.get(u),
                    builder: (context, snap) => ListTile(
                      leading: ProfileAvatar(profile: snap.data, name: snap.data?.alias ?? '?'),
                      title: Text(snap.data?.alias ?? '…'),
                      subtitle: Text(l.invitedViewerIds.contains(u)
                          ? tr('Invitado · solo ver')
                          : tr('Invitado · puede editar')),
                    ),
                  ),
              ],
              if (owner) ...[
                const Divider(),
                SwitchListTile(
                  title: Text(tr('Con el enlace, solo ver')),
                  subtitle: Text(tr('Quien entre con el enlace o el código no podrá añadir ni quitar sitios.')),
                  value: l.joinAsViewer,
                  onChanged: (v) {
                    Navigator.pop(ctx);
                    Db.setJoinAsViewer(l, v);
                  },
                ),
              ],
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _menu(FoodList l, String action) async {
    switch (action) {
      case 'rename':
        final name = await textDialog(context, title: tr('Renombrar lista'), initial: l.name, confirm: tr('Guardar'));
        if (name != null) await Db.renameList(l.id, name);
        break;
      case 'members':
        _members(l);
        break;
      case 'leave':
        final ok = await confirmDialog(context,
            title: tr('Salir de la lista'),
            message: trf('Dejarás de ver "{0}".', [l.name]),
            confirm: tr('Salir'),
            destructive: true);
        if (!ok) return;
        await Db.leaveList(l.id);
        if (mounted) Navigator.pop(context);
        break;
      case 'delete':
        final ok = await confirmDialog(context,
            title: tr('Eliminar lista'),
            message: trf('Se borrará "{0}" para todos los miembros.', [l.name]),
            confirm: tr('Eliminar'),
            destructive: true);
        if (!ok) return;
        if (mounted) Navigator.pop(context);
        await Db.deleteList(l);
        break;
    }
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<FoodList?>(
      stream: _listStream,
      builder: (context, ls) {
        if (ls.hasError) return MessageScaffold(tr('No tienes acceso a esta lista.'));
        if (ls.connectionState == ConnectionState.waiting) return const LoadingScaffold();
        final l = ls.data;
        if (l == null) return MessageScaffold(tr('Esta lista ya no existe.'));
        final me = Db.uid;
        if (!l.memberIds.contains(me)) return _InviteGate(list: l);
        final canEdit = l.canEdit(me);
        return Scaffold(
          appBar: AppBar(
            title: Text(l.name),
            actions: [
              IconButton(
                tooltip: tr('Miembros'),
                icon: const Icon(Icons.group_outlined),
                onPressed: () => _members(l),
              ),
              PopupMenuButton<String>(
                onSelected: (a) => _menu(l, a),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'members', child: Text(tr('Miembros y permisos'))),
                  if (l.ownerId == me) PopupMenuItem(value: 'rename', child: Text(tr('Renombrar'))),
                  if (l.ownerId != me) PopupMenuItem(value: 'leave', child: Text(tr('Salir de la lista'))),
                  if (l.ownerId == me) PopupMenuItem(value: 'delete', child: Text(tr('Eliminar lista'))),
                ],
              ),
            ],
          ),
          floatingActionButton: canEdit
              ? FloatingActionButton.extended(
                  heroTag: 'fab-shared',
                  onPressed: () => _add(l),
                  icon: const Icon(Icons.add),
                  label: Text(tr('Añadir')),
                )
              : null,
          body: StreamBuilder<List<Restaurant>>(
            stream: _restaurants,
            builder: (context, rs) => StreamBuilder<List<Rating>>(
              stream: _ratings,
              builder: (context, rt) {
                if (!rs.hasData) return const Center(child: CircularProgressIndicator());
                final all = [...rs.data!]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
                final ratings = rt.data ?? const <Rating>[];
                final shown = all.where((r) => switch (_filter) {
                      'want' => r.wantBy.contains(me),
                      'went' => r.wentBy.contains(me),
                      'todo' => !r.wentBy.contains(me),
                      _ => true,
                    }).toList();
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                      children: [
                        _header(l, canEdit),
                        const SizedBox(height: 8),
                        _filters(all, me),
                        const SizedBox(height: 4),
                        if (shown.isEmpty)
                          EmptyState(
                            emoji: '🍜',
                            title: tr('Nada por aquí'),
                            message: canEdit ? tr('Añade sitios con el botón +') : tr('Aún no hay sitios en esta lista.'),
                            inList: true,
                          ),
                        for (final r in shown) _tile(l, r, ratings, me),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _header(FoodList l, bool canEdit) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _members(l),
                    child: SizedBox(
                      height: 36,
                      child: Stack(
                        children: [
                          for (var i = 0; i < l.memberIds.length && i < 7; i++)
                            Positioned(
                              left: i * 24.0,
                              child: Container(
                                padding: const EdgeInsets.all(1.5),
                                decoration: BoxDecoration(color: AppColors.surface, shape: BoxShape.circle),
                                child: UserAvatar(uid: l.memberIds[i], name: l.alias(l.memberIds[i]), radius: 16),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (canEdit)
                  FilledButton.tonalIcon(
                    onPressed: () => _invite(l),
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: Text(tr('Invitar')),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            AvailabilityButton(list: l),
            const SizedBox(height: 6),
            Text(
              l.isViewer(Db.uid)
                  ? tr('👀 Puedes ver esta lista y marcar lo tuyo, pero no añadir ni quitar sitios.')
                  : trf('{0} personas · cada uno marca si ha ido o quiere ir', [l.memberIds.length]),
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filters(List<Restaurant> all, String me) {
    final opts = [
      ('all', trf('Todos ({0})', [all.length])),
      ('want', '💚 ${tr('Quiero ir')} (${all.where((r) => r.wantBy.contains(me)).length})'),
      ('went', '✅ ${tr('He ido')} (${all.where((r) => r.wentBy.contains(me)).length})'),
      ('todo', '🆕 ${tr('Sin ir')} (${all.where((r) => !r.wentBy.contains(me)).length})'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final o in opts)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(o.$2),
                selected: _filter == o.$1,
                onSelected: (_) => setState(() => _filter = o.$1),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tile(FoodList l, Restaurant r, List<Rating> allRatings, String me) {
    final ratings = allRatings.where((x) => x.restaurantId == r.id).toList();
    final avg = averageOf(ratings.map((x) => x.average));
    final went = r.wentBy.where(l.memberIds.contains).toList();
    final wentText = went.isEmpty
        ? null
        : trf('Han ido: {0}', [joinNames([for (final u in went) u == me ? tr('tú') : l.alias(u)])]);
    final sub = [
      if (r.subtitle.isNotEmpty) r.subtitle,
      trf('por {0}', [r.proposedBy == me ? tr('ti') : l.alias(r.proposedBy ?? '')]),
    ].join(' · ');
    final iWant = r.wantBy.contains(me);
    final iWent = r.wentBy.contains(me);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _actions(l, r, ratings),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 2),
                    Text(sub, style: TextStyle(fontSize: 13, color: AppColors.muted)),
                    if (wentText != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(wentText, style: TextStyle(fontSize: 13, color: AppColors.mintInk)),
                      ),
                  ],
                ),
              ),
              if (avg != null) Padding(padding: const EdgeInsets.only(right: 4), child: ScoreBadge(avg)),
              IconButton(
                tooltip: tr('Quiero ir'),
                onPressed: () => _toggle(r, 'wantBy', !iWant),
                icon: Text(iWant ? '💚' : '🤍', style: const TextStyle(fontSize: 20)),
              ),
              IconButton(
                tooltip: tr('He ido'),
                onPressed: () => iWent && r.ratedBy.contains(me)
                    ? showSnack(context, tr('Ya lo has valorado: cuenta como visitado.'))
                    : _toggle(r, 'visitedBy', !iWent),
                icon: Icon(iWent ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
                    color: iWent ? AppColors.mintInk : AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Te han invitado a una lista y aún no has respondido.
class _InviteGate extends StatelessWidget {
  final FoodList list;
  const _InviteGate({required this.list});

  @override
  Widget build(BuildContext context) {
    final l = list;
    final me = Db.uid;
    final invited = l.invitedIds.contains(me);
    return Scaffold(
      appBar: AppBar(title: Text(l.name)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('💌', style: TextStyle(fontSize: 56)),
              const SizedBox(height: 12),
              Text(
                invited ? trf('{0} te invita a "{1}"', [l.alias(l.ownerId), l.name]) : tr('No tienes acceso a esta lista.'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              if (invited) ...[
                const SizedBox(height: 8),
                Text(
                  l.invitedViewerIds.contains(me)
                      ? tr('Podrás verla y marcar lo tuyo.')
                      : tr('Podrás añadir sitios y marcar lo tuyo.'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () async {
                    try {
                      await Db.acceptListInvite(l);
                    } catch (e) {
                      if (context.mounted) showSnack(context, trf('No se pudo: {0}', [e]));
                    }
                  },
                  icon: const Icon(Icons.check_rounded),
                  label: Text(tr('Unirme a la lista')),
                ),
                TextButton(
                  onPressed: () async {
                    await Db.declineListInvite(l);
                    if (context.mounted) Navigator.pop(context);
                  },
                  child: Text(tr('No, gracias')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

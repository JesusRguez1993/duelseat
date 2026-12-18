import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/community_score.dart';
import '../widgets/restaurant_contact.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';

/// Acciones sobre los restaurantes personales (guardados y visitados).

Future<void> addMyRestaurant(BuildContext context, {required bool visited}) async {
  final draft = await Navigator.push<RestaurantDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => RestaurantFormScreen(
        title: visited ? 'Restaurante visitado' : 'Guardar restaurante',
        askDate: visited,
        submitLabel: visited ? 'Guardar y valorar' : 'Guardar',
      ),
    ),
  );
  if (draft == null || !context.mounted) return;
  final id = await Db.addMyRestaurant(draft, visited: visited);
  if (visited && context.mounted) {
    await rateMyRestaurant(context, Restaurant(id: id, name: draft.name));
  }
}

Future<void> rateMyRestaurant(BuildContext context, Restaurant r) async {
  final scores = await Navigator.push<Map<String, double?>>(
    context,
    MaterialPageRoute(
      builder: (_) => RateScreen(
        restaurantName: r.name,
        categories: defaultCategories,
        initial: r.scores.isEmpty ? null : r.scores,
      ),
    ),
  );
  if (scores == null) return;
  await Db.updateMyRestaurant(r.id, {
    'scores': scores,
    'status': 'visited',
    if (r.visitedAt == null) 'visitedAt': Timestamp.fromDate(DateTime.now()),
  });
  if (context.mounted && !r.visited) {
    showSnack(context, '¡Valorado! Lo tienes en Mis stats.');
  }
}

Future<void> editMyRestaurant(BuildContext context, Restaurant r) async {
  final draft = await Navigator.push<RestaurantDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => RestaurantFormScreen(
        title: 'Editar restaurante',
        initial: r,
        askDate: r.visited,
      ),
    ),
  );
  if (draft == null) return;
  await Db.updateMyRestaurant(r.id, draft.toMap());
}

void showMyRestaurantSheet(BuildContext context, Restaurant r) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(r.name,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
              subtitle: Text([
                if (r.subtitle.isNotEmpty) r.subtitle,
                if (r.visited && r.visitedAt != null) 'Visitado el ${fmtDate(r.visitedAt)}',
                if (r.notes.isNotEmpty) r.notes,
              ].join('\n')),
              trailing: r.visited ? ScoreBadge(r.average, big: true) : null,
            ),
            if (RestaurantContact.hasAny(r)) ...[
              const Divider(),
              RestaurantContact(r, source: 'mine'),
              CommunityScore(r.osmId),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.star_outline_rounded),
              title: Text(r.visited ? 'Cambiar valoración' : 'He ido: valorar'),
              onTap: () {
                Navigator.pop(ctx);
                rateMyRestaurant(context, r);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Editar datos'),
              onTap: () {
                Navigator.pop(ctx);
                editMyRestaurant(context, r);
              },
            ),
            if (r.visited)
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Volver a guardados'),
                onTap: () {
                  Navigator.pop(ctx);
                  Db.updateMyRestaurant(r.id, {'status': 'pending'});
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('Eliminar'),
              onTap: () async {
                Navigator.pop(ctx);
                final ok = await confirmDialog(context,
                    title: 'Eliminar restaurante',
                    message: '¿Seguro que quieres eliminar "${r.name}"?',
                    confirm: 'Eliminar',
                    destructive: true);
                if (ok) await Db.deleteMyRestaurant(r.id);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

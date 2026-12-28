import 'package:flutter/material.dart';

import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/award_chips.dart';
import '../widgets/community_score.dart';
import '../widgets/rating_progress.dart';
import '../widgets/terrace_info.dart';
import '../widgets/closure_info.dart';
import '../widgets/suggest_edit.dart';
import '../widgets/restaurant_contact.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';
import 'reservations_screen.dart';
import '../l10n/i18n.dart';

/// Acciones sobre los restaurantes personales: quiero ir, visitas, favoritos.

/// Pide la fecha de una visita (por defecto hoy). null = cancelado.
Future<DateTime?> pickVisitDate(BuildContext context, {String help = '¿Cuándo fuiste?'}) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    helpText: help,
    initialDate: now,
    firstDate: DateTime(now.year - 15),
    lastDate: now,
  );
}

Future<Map<String, double?>?> _rate(BuildContext context, Restaurant r) {
  return Navigator.push<Map<String, double?>>(
    context,
    MaterialPageRoute(
      builder: (_) => RateScreen(
        restaurantName: r.name,
        categories: defaultCategories,
        initial: r.scores.isEmpty ? null : r.scores,
      ),
    ),
  );
}

/// Si ya tienes el sitio, avisa y te lleva a su ficha (o suma la visita) en vez de
/// duplicarlo. Devuelve true si ya lo tenías (y no hay que crearlo).
Future<bool> handleExisting(BuildContext context, RestaurantDraft d, {bool visited = false}) async {
  final r = await Db.findMine(d);
  if (r == null || !context.mounted) return false;
  final where = r.visited ? 'Visitados' : (r.wantToGo ? 'Quiero ir' : 'Mis sitios');
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Ya lo tienes')),
      content: Text(trf('"{0}" ya está en {1}.', [r.name, where])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
        if (visited)
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'visit'),
            child: Text(r.visited ? tr('Sumar visita') : tr('He ido')),
          ),
        FilledButton(onPressed: () => Navigator.pop(ctx, 'open'), child: Text(tr('Ver ficha'))),
      ],
    ),
  );
  if (!context.mounted) return true;
  if (action == 'open') showMyRestaurantSheet(context, r);
  if (action == 'visit') {
    r.visited ? await addRepeatVisit(context, r) : await markVisited(context, r);
  }
  return true;
}

/// Guarda un sitio (de Explorar, del buscador o de Terrazas) como visitado: fecha,
/// valoración y visita. Si ya lo tenías, suma la visita al que ya está.
Future<void> addPlaceAsVisited(BuildContext context, RestaurantDraft d) async {
  final existing = await Db.findMine(d);
  if (!context.mounted) return;
  if (existing != null) {
    existing.visited ? await addRepeatVisit(context, existing) : await markVisited(context, existing);
    return;
  }
  final date = await pickVisitDate(context);
  if (date == null || !context.mounted) return;
  final id = await Db.addMyRestaurant(d.copyWith(visitedAt: date), visited: true);
  if (!context.mounted) return;
  final r = Restaurant(id: id, name: d.name);
  final scores = await _rate(context, r);
  if (scores != null) await Db.saveMyRating(r, scores, date: date);
  if (context.mounted) showSnack(context, tr('¡Visita guardada! Ya está en Visitados.'));
}

/// Guarda un sitio en "Quiero ir" (avisando si ya lo tienes).
Future<void> addPlaceWantToGo(BuildContext context, RestaurantDraft d) async {
  if (await handleExisting(context, d)) return;
  await Db.addMyRestaurant(d, visited: false);
  if (context.mounted) showSnack(context, tr('Guardado en "Quiero ir" 🔖'));
}

Future<void> addMyRestaurant(BuildContext context, {required bool visited}) async {
  final draft = await Navigator.push<RestaurantDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => RestaurantFormScreen(
        title: visited ? tr('Restaurante visitado') : tr('Quiero ir'),
        askDate: visited,
        submitLabel: visited ? tr('Guardar y valorar') : tr('Guardar'),
      ),
    ),
  );
  if (draft == null || !context.mounted) return;
  if (await handleExisting(context, draft, visited: visited)) return;
  final id = await Db.addMyRestaurant(draft, visited: visited);
  if (visited && context.mounted) {
    final scores = await _rate(context, Restaurant(id: id, name: draft.name));
    if (scores != null) {
      await Db.saveMyRating(Restaurant(id: id, name: draft.name), scores,
          date: draft.visitedAt ?? DateTime.now());
    }
  }
}

/// "He ido": pide la fecha, valora y suma la visita.
Future<void> markVisited(BuildContext context, Restaurant r) async {
  final date = await pickVisitDate(context);
  if (date == null || !context.mounted) return;
  final scores = await _rate(context, r);
  await Db.addVisit(r, date, scores: scores);
  if (context.mounted) showSnack(context, tr('¡Visita guardada! Ya está en Visitados.'));
}

/// Repite visita: fecha y, si quiere, actualiza la valoración.
Future<void> addRepeatVisit(BuildContext context, Restaurant r) async {
  final date = await pickVisitDate(context, help: tr('¿Cuándo volviste?'));
  if (date == null || !context.mounted) return;
  await Db.addVisit(r, date);
  if (!context.mounted) return;
  final again = await confirmDialog(
    context,
    title: trf('Visita nº {0} guardada', [r.visitCount + 1]),
    message: tr('¿Ha cambiado tu opinión? Si vuelves a valorar, se guarda tu nota de esta '
        'visita y podrás ver cómo evoluciona el sitio.'),
    confirm: tr('Valorar esta visita'),
    cancel: tr('Mantener mi nota'),
  );
  if (again && context.mounted) {
    final scores = await _rate(context, r);
    if (scores != null) await Db.saveMyRating(r, scores, date: date);
  }
}

/// Cambia la valoración (o, si aún no fue, hace el flujo de "He ido").
Future<void> rateMyRestaurant(BuildContext context, Restaurant r) async {
  if (!r.visited) return markVisited(context, r);
  final scores = await _rate(context, r);
  if (scores == null) return;
  await Db.saveMyRating(r, scores, date: r.lastVisit);
}

Future<void> editMyRestaurant(BuildContext context, Restaurant r) async {
  final draft = await Navigator.push<RestaurantDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => RestaurantFormScreen(title: tr('Editar restaurante'), initial: r),
    ),
  );
  if (draft == null) return;
  final data = draft.toMap()..remove('visitedAt');
  await Db.updateMyRestaurant(r.id, data);
}

void showMyRestaurantSheet(BuildContext context, Restaurant r) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      final visitsText = r.visited
          ? '${r.visitCount} ${r.visitCount == 1 ? 'visita' : 'visitas'}'
              '${r.lastVisit != null ? ' · última el ${fmtDate(r.lastVisit)}' : ''}'
          : null;
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(r.name,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                subtitle: Text([
                  if (r.subtitle.isNotEmpty) r.subtitle,
                  if (visitsText != null) visitsText,
                  if (r.notes.isNotEmpty) r.notes,
                ].join('\n')),
                trailing: r.visited ? ScoreBadge(r.average, big: true) : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilterChip(
                      avatar: Icon(
                          r.wantToGo ? Icons.bookmark_rounded : Icons.bookmark_outline_rounded,
                          size: 18,
                          color: AppColors.aubergineSoft),
                      label: Text(r.visited ? tr('Quiero volver') : tr('Quiero ir')),
                      selected: r.wantToGo,
                      onSelected: (v) {
                        Navigator.pop(ctx);
                        Db.setWantToGo(r.id, v);
                      },
                    ),
                    if (r.visited)
                      FilterChip(
                        avatar: Icon(
                            r.favorite ? Icons.favorite_rounded : Icons.favorite_outline_rounded,
                            size: 18,
                            color: const Color(0xFFD6336C)),
                        label: Text(tr('Favorito')),
                        selected: r.favorite,
                        onSelected: (v) {
                          Navigator.pop(ctx);
                          Db.setFavorite(r.id, v);
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              TerraceInfo(placeId: r.osmId, name: r.name, lat: r.lat, lng: r.lng),
              ClosureInfo(placeId: r.osmId, name: r.name),
              Center(
                child: SuggestEditButton(
                  placeId: r.osmId, name: r.name, cuisine: r.cuisine, address: r.address,
                  phone: r.phone, website: r.website,
                ),
              ),
              RatingProgress(r),
              RestaurantContact(r, source: 'mine'),
              AwardChips(r.osmId),
              CommunityScore(r.osmId),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.event_available_rounded),
                title: Text(tr('Tengo reserva')),
                subtitle: Text(tr('Te preguntaremos después si fuiste')),
                onTap: () {
                  Navigator.pop(ctx);
                  addReservation(context,
                      place: RestaurantDraft(
                        name: r.name, zone: r.zone, cuisine: r.cuisine, address: r.address,
                        lat: r.lat, lng: r.lng, phone: r.phone, website: r.website, osmId: r.osmId,
                      ));
                },
              ),
              if (!r.visited)
                ListTile(
                  leading: const Icon(Icons.check_circle_outline_rounded),
                  title: Text(tr('He ido: guardar visita y valorar')),
                  onTap: () {
                    Navigator.pop(ctx);
                    markVisited(context, r);
                  },
                )
              else ...[
                ListTile(
                  leading: const Icon(Icons.replay_rounded),
                  title: Text(tr('He vuelto: sumar visita')),
                  onTap: () {
                    Navigator.pop(ctx);
                    addRepeatVisit(context, r);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.star_outline_rounded),
                  title: Text(tr('Cambiar valoración')),
                  onTap: () {
                    Navigator.pop(ctx);
                    rateMyRestaurant(context, r);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.event_note_outlined),
                  title: Text(trf('Visitas ({0})', [r.visitCount])),
                  subtitle: Text(tr('Ver las fechas o quitar una')),
                  onTap: () {
                    Navigator.pop(ctx);
                    manageVisits(context, r);
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(tr('Editar datos')),
                onTap: () {
                  Navigator.pop(ctx);
                  editMyRestaurant(context, r);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: Text(tr('Eliminar')),
                onTap: () async {
                  Navigator.pop(ctx);
                  final ok = await confirmDialog(context,
                      title: tr('Eliminar restaurante'),
                      message: trf('¿Seguro que quieres eliminar "{0}"? Se borrarán sus visitas.', [r.name]),
                      confirm: tr('Eliminar'),
                      destructive: true);
                  if (ok) await Db.deleteMyRestaurant(r.id);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}


/// Lista de visitas con su fecha; se puede quitar la que elijas. Si quitas la única,
/// pregunta si lo dejas en "Quiero ir".
Future<void> manageVisits(BuildContext context, Restaurant r) async {
  final dates = [...r.visitDates]..sort((a, b) => b.compareTo(a));
  if (dates.isEmpty && r.visitedAt != null) dates.add(r.visitedAt!);
  final pick = await showModalBottomSheet<DateTime>(
    context: context,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(trf('Visitas a {0}', [r.name]), style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text(tr('Toca la papelera para quitar una')),
          ),
          for (final d in dates)
            ListTile(
              leading: const Icon(Icons.event_available_rounded),
              title: Text(fmtDate(d)),
              trailing: IconButton(
                tooltip: tr('Quitar esta visita'),
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () => Navigator.pop(ctx, d),
              ),
            ),
        ],
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  bool? keep;
  if (dates.length <= 1) {
    keep = await confirmDialog(context,
        title: tr('Era tu única visita'),
        message: tr('Dejará de estar en Visitados (tu valoración se guarda). ¿Lo dejo en "Quiero ir"?'),
        confirm: tr('Sí, en Quiero ir'),
        cancel: tr('No'));
    if (!context.mounted) return;
  } else {
    final ok = await confirmDialog(context,
        title: tr('Quitar visita'), message: trf('Se quitará la visita del {0}.', [fmtDate(pick)]), confirm: tr('Quitar'));
    if (!ok) return;
  }
  await Db.removeVisit(r, pick, keepWantToGo: keep);
  if (context.mounted) showSnack(context, tr('Visita quitada.'));
}

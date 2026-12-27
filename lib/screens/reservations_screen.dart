import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/profile.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/category.dart';
import '../models/restaurant.dart';
import '../services/db.dart';
import '../services/reservations.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'rate_screen.dart';
import 'restaurant_form_screen.dart';
import '../l10n/i18n.dart';

const _days = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

String _two(int v) => v.toString().padLeft(2, '0');

/// "lun 4 ene · 13:30" (con el año si no es el actual).
String fmtReservation(DateTime d) {
  final year = d.year != DateTime.now().year ? ' ${d.year}' : '';
  return '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}$year · ${_two(d.hour)}:${_two(d.minute)}';
}

String reservationLine(Reservation r) =>
    [fmtReservation(r.at), if (r.people > 0) '${r.people} ${r.people == 1 ? 'persona' : 'personas'}'].join(' · ');

/// Nueva reserva: elige el sitio (si no viene dado) y después día, hora y personas.
Future<void> addReservation(BuildContext context, {RestaurantDraft? place}) async {
  place ??= await Navigator.push<RestaurantDraft>(
    context,
    MaterialPageRoute(
      builder: (_) => RestaurantFormScreen(
          title: tr('Nueva reserva'), submitLabel: tr('Siguiente'), pickFromMine: true, returnOnPick: true),
    ),
  );
  if (place == null || !context.mounted) return;
  final r = await _editWhen(
    context,
    Reservation(
      name: place.name, at: _defaultTime(), address: place.address, zone: place.zone,
      cuisine: place.cuisine, phone: place.phone, website: place.website, placeId: place.osmId,
      lat: place.lat, lng: place.lng,
    ),
  );
  if (r == null || !context.mounted) return;
  try {
    await Reservations.save(r);
    if (context.mounted) {
      showSnack(context, tr('Reserva guardada 📅 Te avisaremos para valorarla después.'));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
  }
}

DateTime _defaultTime() {
  final n = DateTime.now().add(const Duration(days: 1));
  return DateTime(n.year, n.month, n.day, 21);
}

/// Formulario de día, hora, personas y notas. null = cancelado.
Future<Reservation?> _editWhen(BuildContext context, Reservation r) {
  var at = r.at;
  var people = r.people == 0 ? 2 : r.people;
  final notes = TextEditingController(text: r.notes);
  final withIds = <String>{...r.withIds};
  final friends = Db.friendUids().then((u) async =>
      (await Future.wait(u.map(ProfileCache.get))).whereType<UserProfile>().toList()
        ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase())));
  return showDialog<Reservation>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_rounded),
              title: Text(fmtReservation(at).split(' · ').first),
              subtitle: Text(tr('Día')),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: ctx,
                  helpText: tr('Día de la reserva'),
                  initialDate: at,
                  firstDate: DateTime(now.year - 1),
                  lastDate: DateTime(now.year + 2),
                );
                if (d != null) setS(() => at = DateTime(d.year, d.month, d.day, at.hour, at.minute));
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_rounded),
              title: Text('${_two(at.hour)}:${_two(at.minute)}'),
              subtitle: Text(tr('Hora')),
              onTap: () async {
                final t = await showTimePicker(
                  context: ctx,
                  helpText: tr('Hora de la reserva'),
                  initialTime: TimeOfDay(hour: at.hour, minute: at.minute),
                );
                if (t != null) setS(() => at = DateTime(at.year, at.month, at.day, t.hour, t.minute));
              },
            ),
            Row(
              children: [
                const Icon(Icons.group_outlined),
                const SizedBox(width: 16),
                Expanded(child: Text('$people ${people == 1 ? 'persona' : 'personas'}')),
                IconButton(
                  tooltip: tr('Menos'),
                  onPressed: people > 1 ? () => setS(() => people--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                ),
                IconButton(
                  tooltip: tr('Más'),
                  onPressed: people < 30 ? () => setS(() => people++) : null,
                  icon: const Icon(Icons.add_circle_outline),
                ),
              ],
            ),
            TextField(
              controller: notes,
              maxLength: 200,
              decoration: InputDecoration(labelText: tr('Notas (opcional)'), hintText: tr('Terraza, a nombre de…')),
            ),
            FutureBuilder<List<UserProfile>>(
              future: friends,
              builder: (context, snap) {
                final list = snap.data ?? const <UserProfile>[];
                if (list.isEmpty) return const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('¿Con quién vas? (opcional, solo lo ves tú)'),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in list.take(20))
                          FilterChip(
                            label: Text(f.alias),
                            selected: withIds.contains(f.uid),
                            onSelected: (v) => setS(() => v ? withIds.add(f.uid) : withIds.remove(f.uid)),
                          ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancelar'))),
          FilledButton(
            onPressed: () => Navigator.pop(
                ctx, r.copyWith(at: at, people: people, notes: notes.text.trim(), withIds: withIds.toList())),
            child: Text(tr('Guardar')),
          ),
        ],
      ),
    ),
  );
}

/// "¿Fuiste?": sí (valorar, obligatorio), no fui, o cambió de día.
Future<void> answerReservation(BuildContext context, Reservation r) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(trf('¿Fuiste a {0}?', [r.name]), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
            subtitle: Text(trf('Tenías reserva el {0}', [reservationLine(r)])),
          ),
          ListTile(
            leading: const Icon(Icons.star_rounded),
            title: Text(tr('Sí, fui: valorar')),
            subtitle: Text(tr('Se suma la visita con la fecha de la reserva')),
            onTap: () => Navigator.pop(ctx, 'went'),
          ),
          ListTile(
            leading: const Icon(Icons.close_rounded),
            title: Text(tr('No fui')),
            onTap: () => Navigator.pop(ctx, 'noshow'),
          ),
          ListTile(
            leading: const Icon(Icons.edit_calendar_outlined),
            title: Text(tr('La cambié de día')),
            onTap: () => Navigator.pop(ctx, 'move'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  try {
    switch (choice) {
      case 'went':
        final scores = await Navigator.push<Map<String, double?>>(
          context,
          MaterialPageRoute(
            builder: (_) => RateScreen(
              restaurantName: r.name,
              categories: defaultCategories,
              note: tr('Valóralo para guardar la visita.'),
            ),
          ),
        );
        if (scores == null) return; // sin valoración no cambia nada
        await Reservations.went(r, scores);
        if (context.mounted) showSnack(context, trf('"{0}" guardado en Visitados ✅', [r.name]));
      case 'noshow':
        final keep = await confirmDialog(
          context,
          title: tr('No fuiste'),
          message: tr('¿Lo dejo en tu lista "Quiero ir" para otra ocasión?'),
          confirm: tr('Sí, dejarlo'),
          cancel: tr('No, quitarlo'),
        );
        await Reservations.noShow(r, keepWantToGo: keep);
        if (context.mounted) showSnack(context, tr('Anotado: no fuiste.'));
      case 'move':
        final moved = await _editWhen(context, r);
        if (moved != null) await Reservations.save(moved);
    }
  } catch (e) {
    if (context.mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
  }
}

class ReservationsScreen extends StatefulWidget {
  const ReservationsScreen({super.key});

  @override
  State<ReservationsScreen> createState() => _ReservationsScreenState();
}

class _ReservationsScreenState extends State<ReservationsScreen> {
  late final Stream<List<Reservation>> _items = Reservations.stream();
  bool _importing = false;

  Future<void> _import() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any, withData: true);
    final file = res?.files.single;
    if (file?.bytes == null) return;
    setState(() => _importing = true);
    try {
      final r = await Reservations.importBytes(file!.bytes!, fileName: file.name);
      if (!mounted) return;
      showSnack(
        context,
        r.added + r.updated == 0
            ? tr('No he encontrado reservas en ese archivo.')
            : [
                if (r.added > 0) '${r.added} ${r.added == 1 ? 'reserva nueva' : 'reservas nuevas'}',
                if (r.updated > 0) '${r.updated} ya estaban (actualizadas)',
              ].join(' · '),
      );
    } catch (e) {
      if (mounted) showSnack(context, trf('No pude leer el archivo: {0}', [e]));
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _menu(Reservation r, String action) async {
    switch (action) {
      case 'calendar':
        await launchUrl(r.googleCalendarUrl, mode: LaunchMode.externalApplication);
      case 'edit':
        final moved = await _editWhen(context, r);
        if (moved != null) await Reservations.save(moved);
      case 'cancel':
        await Reservations.setStatus(r, 'cancelled');
        if (mounted) showSnack(context, tr('Reserva cancelada. El sitio sigue en "Quiero ir".'));
      case 'delete':
        final ok = await confirmDialog(context,
            title: tr('Borrar reserva'), message: tr('Se borra solo la reserva, no el sitio.'), confirm: tr('Borrar'));
        if (ok) await Reservations.delete(r);
      case 'answer':
        await answerReservation(context, r);
    }
  }

  Widget _card(Reservation r) {
    final outline = Theme.of(context).colorScheme.outline;
    final (label, color) = switch (r.status) {
      'went' => ('✅ Fuiste', AppColors.mintInk),
      'noshow' => ('No fuiste', outline),
      'cancelled' => ('Cancelada', outline),
      _ => r.due ? ('¿Fuiste?', AppColors.peachInk) : ('Próxima', AppColors.aubergineSoft),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: r.due ? AppColors.peachSoft : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(r.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ),
                Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
                PopupMenuButton<String>(
                  onSelected: (a) => _menu(r, a),
                  itemBuilder: (_) => [
                    if (r.status == 'upcoming' && !r.due) ...[
                      PopupMenuItem(value: 'calendar', child: Text(tr('Añadir a Google Calendar'))),
                      PopupMenuItem(value: 'edit', child: Text(tr('Cambiar día u hora'))),
                      PopupMenuItem(value: 'cancel', child: Text(tr('La he cancelado'))),
                    ],
                    if (r.status != 'upcoming' || r.due)
                      PopupMenuItem(value: 'answer', child: Text(tr('Cambiar respuesta'))),
                    PopupMenuItem(value: 'delete', child: Text(tr('Borrar'))),
                  ],
                ),
              ],
            ),
            Text(reservationLine(r), style: const TextStyle(fontWeight: FontWeight.w600)),
            if (r.cuisine.isNotEmpty || r.address.isNotEmpty)
              Text([tr(r.cuisine), r.address].where((v) => v.isNotEmpty).join(' · '),
                  style: TextStyle(color: outline, fontSize: 13)),
            if (r.notes.isNotEmpty) Text(r.notes, style: TextStyle(color: outline, fontSize: 13)),
            if (r.due)
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8, top: 6),
                  child: FilledButton.icon(
                    onPressed: () => answerReservation(context, r),
                    icon: const Icon(Icons.rate_review_outlined, size: 18),
                    label: Text(tr('¿Fuiste? Contesta')),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outline = Theme.of(context).colorScheme.outline;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Reservas')),
        actions: [
          IconButton(
            tooltip: tr('Importar (.ics o .json)'),
            onPressed: _importing ? null : _import,
            icon: _importing
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.file_upload_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => addReservation(context),
        icon: const Icon(Icons.add),
        label: Text(tr('Nueva reserva')),
      ),
      body: StreamBuilder<List<Reservation>>(
        stream: _items,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final all = snap.data!;
          final due = all.where((r) => r.due).toList();
          final next = all.where((r) => r.upcoming).toList();
          final past = all.where((r) => r.status != 'upcoming').toList()..sort((a, b) => b.at.compareTo(a.at));
          Widget title(String t) => Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                child: Text(t, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 32),
                  child: Column(
                    children: [
                      const Text('📅', style: TextStyle(fontSize: 48)),
                      const SizedBox(height: 8),
                      Text(tr('Aún no tienes reservas'),
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                      const SizedBox(height: 6),
                      Text(
                        tr('Añádela a mano con "Nueva reserva" o importa el archivo de calendario (.ics) '
                        'que traen los correos de confirmación ("Añadir al calendario"). '
                        'Cuando pase la hora, te preguntaremos si fuiste para valorarlo.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: outline),
                      ),
                    ],
                  ),
                ),
              if (due.isNotEmpty) ...[title(tr('¿Fuiste?')), for (final r in due) _card(r)],
              if (next.isNotEmpty) ...[title(tr('Próximas')), for (final r in next) _card(r)],
              if (past.isNotEmpty) ...[title(tr('Anteriores')), for (final r in past.take(30)) _card(r)],
            ],
          );
        },
      ),
    );
  }
}

/// Inicio: pregunta por las reservas pasadas y enseña la próxima.
class ReservationsHomeCard extends StatelessWidget {
  final Stream<List<Reservation>> stream;
  const ReservationsHomeCard({super.key, required this.stream});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Reservation>>(
      stream: stream,
      builder: (context, snap) {
        final all = snap.data ?? const <Reservation>[];
        final due = all.where((r) => r.due).toList();
        final next = all.where((r) => r.upcoming).toList();
        if (due.isEmpty && next.isEmpty) return const SizedBox.shrink();
        void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationsScreen()));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in due.take(2))
              Card(
                margin: const EdgeInsets.only(top: 12),
                color: AppColors.peachSoft,
                child: ListTile(
                  leading: Icon(Icons.rate_review_outlined, color: AppColors.peachInk),
                  title: Text(trf('¿Qué tal en {0}?', [r.name]), style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(trf('Tenías reserva el {0}. ¿Fuiste?', [fmtReservation(r.at)])),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => answerReservation(context, r),
                ),
              ),
            if (next.isNotEmpty)
              Card(
                margin: const EdgeInsets.only(top: 12),
                child: ListTile(
                  leading: Icon(Icons.event_available_rounded, color: AppColors.aubergineSoft),
                  title: Text(trf('Próxima reserva: {0}', [next.first.name]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text([
                    reservationLine(next.first),
                    if (next.length > 1) '+${next.length - 1} más',
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: open,
                ),
              ),
          ],
        );
      },
    );
  }
}

import 'package:flutter/material.dart';

import '../services/push.dart';

import 'reservations_screen.dart';

import '../services/notify.dart';
import '../utils/format.dart';
import '../utils/nav.dart';
import '../widgets/common.dart';
import 'duel_screen.dart';
import 'visit_inbox_screen.dart';
import '../l10n/i18n.dart';

/// Campana de avisos.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  late final Stream<List<AppNotice>> _items = Notify.stream();
  late Future<bool> _push = Push.enabled();

  static IconData _icon(String type) => switch (type) {
        'friend_request' || 'friend_accepted' => Icons.people_alt_outlined,
        'duel_invite' => Icons.sports_kabaddi_rounded,
        'duel_finished' => Icons.emoji_events_outlined,
        'duel_reminder' => Icons.alarm_rounded,
        'list_added' => Icons.playlist_add_rounded,
        'reservation_reminder' => Icons.event_available_rounded,
        'reservation_check' => Icons.rate_review_outlined,
        _ => Icons.restaurant_menu_rounded,
      };

  void _open(AppNotice n) {
    Notify.markRead(n.id).catchError((_) {});
    final l = n.link;
    if (l.startsWith('duel:')) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => DuelScreen(listId: l.substring(5))));
    } else if (l == 'friends') {
      Navigator.pop(context);
      homeTab.value = Tabs.friends;
    } else if (l.startsWith('list:')) {
      Navigator.pop(context);
      homeTab.value = Tabs.sites;
    } else if (l.startsWith('reservation:')) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationsScreen()));
    } else if (l == 'preload') {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const VisitInboxScreen()));
    }
  }

  /// Activar o desactivar los avisos en el móvil (con la app cerrada).
  Widget _pushCard() => FutureBuilder<bool>(
        future: _push,
        builder: (context, snap) {
          final on = snap.data == true;
          return Card(
            child: SwitchListTile(
              secondary: const Icon(Icons.notifications_active_outlined),
              title: Text(tr('Avisos en el móvil'), style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text(on
                  ? tr('Activados en este dispositivo. Llegan en unos minutos (como mucho 2 horas).')
                  : tr('Te avisamos aunque tengas la app cerrada: retos, resultados, reservas…')),
              value: on,
              onChanged: (v) async {
                final messenger = ScaffoldMessenger.of(context);
                if (v) {
                  final msg = await Push.enable();
                  messenger.showSnackBar(SnackBar(content: Text(msg)));
                } else {
                  await Push.disable();
                }
                if (mounted) setState(() => _push = Push.enabled());
              },
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Avisos')),
        actions: [
          TextButton(
            onPressed: () => Notify.markAllRead().catchError((_) {}),
            child: Text(tr('Marcar leídos'), style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: StreamBuilder<List<AppNotice>>(
        stream: _items,
        builder: (context, snap) {
          final items = snap.data ?? const <AppNotice>[];
          if (snap.hasData && items.isEmpty) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                if (Push.available) _pushCard(),
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr('No tienes avisos. Aquí verás retos, propuestas, resultados y amigos.'),
                      textAlign: TextAlign.center),
                ),
              ],
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (Push.available) _pushCard(),
              for (final n in items)
                Dismissible(
                  key: ValueKey(n.id),
                  onDismissed: (_) => Notify.clear(n.id).catchError((_) {}),
                  child: Card(
                    color: n.read ? null : Theme.of(context).colorScheme.primaryContainer,
                    child: ListTile(
                      leading: Icon(_icon(n.type)),
                      title: Text(n.title,
                          style: TextStyle(fontWeight: n.read ? FontWeight.w500 : FontWeight.w800)),
                      subtitle: Text([n.body, if (n.at != null) fmtDate(n.at)].join('\n')),
                      isThreeLine: true,
                      onTap: () => _open(n),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              SectionTitle(tr('Desliza un aviso para borrarlo')),
            ],
          );
        },
      ),
    );
  }
}

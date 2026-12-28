import 'package:flutter/material.dart';

import 'wrapped_screen.dart';
import '../services/push.dart';

import 'reservations_screen.dart';

import '../services/notify.dart';
import '../utils/format.dart';
import '../utils/nav.dart';
import '../widgets/common.dart';
import 'duel_screen.dart';
import 'shared_list_screen.dart';
import '../theme.dart';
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
        'duel_rematch' => Icons.replay_rounded,
        'duel_update' => Icons.campaign_outlined,
        'list_invite' => Icons.group_add_outlined,
        'duel_reminder' => Icons.alarm_rounded,
        'list_added' => Icons.playlist_add_rounded,
        'reservation_reminder' => Icons.event_available_rounded,
        'reservation_check' => Icons.rate_review_outlined,
        'wrapped' => Icons.card_giftcard_rounded,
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
      Navigator.push(context,
          MaterialPageRoute(builder: (_) => SharedListScreen(listId: l.substring(5))));
    } else if (l.startsWith('reservation:')) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => const ReservationsScreen()));
    } else if (l == 'wrapped') {
      final y = Wrapped.openYear();
      if (y != null) Navigator.push(context, MaterialPageRoute(builder: (_) => WrappedScreen(year: y)));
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
                  child: _NoticeCard(notice: n, icon: _icon(n.type), onTap: () => _open(n)),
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

/// Aviso de la campana. Los no leídos se distinguen bien también en modo oscuro: fondo
/// melocotón, raya a la izquierda, punto y negrita; los leídos, apagados.
class _NoticeCard extends StatelessWidget {
  final AppNotice notice;
  final IconData icon;
  final VoidCallback onTap;
  const _NoticeCard({required this.notice, required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final unread = !notice.read;
    final n = notice;
    return Opacity(
      opacity: unread ? 1 : 0.72,
      child: Card(
        clipBehavior: Clip.antiAlias,
        color: unread ? AppColors.peachSoft : null,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 5, color: unread ? AppColors.peach : Colors.transparent),
              Expanded(
                child: ListTile(
                  leading: Icon(icon, color: unread ? AppColors.peachInk : AppColors.muted),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(n.title,
                            style: TextStyle(
                                fontWeight: unread ? FontWeight.w800 : FontWeight.w500,
                                color: unread ? AppColors.ink : AppColors.muted)),
                      ),
                      if (unread)
                        Container(
                          width: 9,
                          height: 9,
                          margin: const EdgeInsets.only(left: 6),
                          decoration: BoxDecoration(color: AppColors.peach, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                  subtitle: Text([n.body, if (n.at != null) fmtDate(n.at)].join('\n'),
                      style: TextStyle(color: AppColors.muted)),
                  isThreeLine: true,
                  onTap: onTap,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

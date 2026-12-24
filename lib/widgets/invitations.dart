import 'package:flutter/material.dart';

import '../models/food_list.dart';
import '../services/db.dart';
import '../theme.dart';
import '../screens/duel_screen.dart';
import 'avatar.dart';
import 'common.dart';
import '../l10n/i18n.dart';

/// "Te han retado": duelos a los que te han invitado, con aceptar o rechazar.
class InvitationsSection extends StatefulWidget {
  final EdgeInsetsGeometry padding;
  const InvitationsSection({super.key, this.padding = EdgeInsets.zero});

  @override
  State<InvitationsSection> createState() => _InvitationsSectionState();
}

class _InvitationsSectionState extends State<InvitationsSection> {
  late final Stream<List<FoodList>> _stream = Db.invitationsStream();
  final Set<String> _busy = {};

  Future<void> _answer(FoodList l, bool accept) async {
    setState(() => _busy.add(l.id));
    try {
      if (accept) {
        await Db.acceptInvite(l);
        if (!mounted) return;
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => DuelScreen(listId: l.id)),
        );
      } else {
        await Db.declineInvite(l);
      }
    } catch (e) {
      if (mounted) {
        showSnack(context, accept
            ? tr('No se pudo aceptar: puede que el duelo ya haya empezado o esté completo.')
            : trf('No se pudo rechazar: {0}', [e]));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(l.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<FoodList>>(
      stream: _stream,
      builder: (context, snap) {
        final list = snap.data ?? const <FoodList>[];
        if (list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: widget.padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionTitle(tr('Te han retado')),
              for (final l in list)
                Card(
                  color: AppColors.peachSoft,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            UserAvatar(uid: l.ownerId, name: l.alias(l.ownerId), radius: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(l.name,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w800, fontSize: 17)),
                                  Text(
                                    [
                                      '${l.alias(l.ownerId)} te reta',
                                      l.endMode == 'date'
                                          ? '${l.durationDays} días'
                                          : '${l.perPerson} sitios por persona',
                                      if (l.prize.isNotEmpty) 'premio: ${l.prize}',
                                    ].join(' · '),
                                    style: TextStyle(color: AppColors.peachInk),
                                  ),
                                  if (l.memberIds.length > 1)
                                    Text('Ya están: ${l.members.values.join(', ')}',
                                        style: TextStyle(
                                            color: AppColors.muted, fontSize: 13)),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: _busy.contains(l.id) ? null : () => _answer(l, false),
                                child: Text(tr('Ahora no')),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton(
                                onPressed: _busy.contains(l.id) ? null : () => _answer(l, true),
                                child: Text(tr('¡Acepto!')),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

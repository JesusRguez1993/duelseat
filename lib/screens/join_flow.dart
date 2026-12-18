import 'package:flutter/material.dart';

import '../services/db.dart';
import '../services/metrics.dart';
import '../widgets/common.dart';
import 'duel_screen.dart';
import 'shared_list_screen.dart';

/// Pide un código de invitación, se une y abre el duelo o la lista.
Future<void> joinWithCodeFlow(BuildContext context) async {
  final code = await textDialog(
    context,
    title: 'Unirme con código',
    label: 'Código de invitación',
    confirm: 'Unirme',
    uppercase: true,
  );
  if (code == null || !context.mounted) return;
  try {
    final res = await Db.joinWithCode(code);
    Metrics.log(Ev.joinCode, {'type': res.type});
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => res.type == 'duel'
            ? DuelScreen(listId: res.listId)
            : SharedListScreen(listId: res.listId),
      ),
    );
  } on JoinError catch (e) {
    if (context.mounted) showSnack(context, e.message);
  } catch (e) {
    if (context.mounted) showSnack(context, 'No ha sido posible unirse: $e');
  }
}

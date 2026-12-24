import 'package:flutter/material.dart';

import '../services/db.dart';
import '../services/metrics.dart';
import '../widgets/common.dart';
import 'duel_screen.dart';
import 'shared_list_screen.dart';
import '../l10n/i18n.dart';

/// Pide un código de invitación, se une y abre el duelo o la lista.
Future<void> joinWithCodeFlow(BuildContext context) async {
  final code = await textDialog(
    context,
    title: tr('Unirme con código'),
    label: tr('Código de invitación'),
    confirm: tr('Unirme'),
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
    if (context.mounted) showSnack(context, trf('No ha sido posible unirse: {0}', [e]));
  }
}

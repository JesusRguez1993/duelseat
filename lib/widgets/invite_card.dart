import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/metrics.dart';
import 'common.dart';
import '../l10n/i18n.dart';

/// Tarjeta con el código de invitación y botón para copiarlo.
class InviteCard extends StatelessWidget {
  final String code;
  final String text;

  const InviteCard({super.key, required this.code, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Código de invitación'),
                      style: TextStyle(color: scheme.onSecondaryContainer)),
                  const SizedBox(height: 4),
                  SelectableText(
                    code,
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 4,
                      color: scheme.onSecondaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(text,
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSecondaryContainer)),
                ],
              ),
            ),
            IconButton.filledTonal(
              tooltip: tr('Copiar'),
              icon: const Icon(Icons.copy),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(
                    text: trf('¡Únete en DuelsEat con el código {0}!', [code])));
                Metrics.log(Ev.inviteCopy);
                if (context.mounted) showSnack(context, tr('Copiado. Pégalo por WhatsApp 😉'));
              },
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/metrics.dart';
import '../utils/invite_link.dart';
import 'common.dart';
import '../l10n/i18n.dart';

/// Tarjeta para invitar: enlace que abre la app y te mete dentro (y el código, por si acaso).
class InviteCard extends StatelessWidget {
  final String code;
  final String text;
  final bool duel;
  final String name;
  final String? title;

  const InviteCard({
    super.key,
    required this.code,
    required this.text,
    this.duel = true,
    this.name = '',
    this.title,
  });

  Future<void> _share(BuildContext context) async {
    final msg = InviteLink.message(code, duel: duel, name: name);
    Metrics.log(Ev.inviteShare, {'type': duel ? 'duel' : 'list'});
    try {
      final r = await SharePlus.instance.share(ShareParams(text: msg));
      if (r.status != ShareResultStatus.unavailable) return;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: msg));
    if (context.mounted) showSnack(context, tr('Enlace copiado. Pégalo por WhatsApp 😉'));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSecondaryContainer;
    return Card(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title ?? tr('Invita con un enlace'),
                style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
            const SizedBox(height: 4),
            Text(text, style: TextStyle(fontSize: 13, color: ink)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _share(context),
                    icon: const Icon(Icons.ios_share_rounded),
                    label: Text(tr('Compartir enlace')),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: tr('Copiar enlace'),
                  icon: const Icon(Icons.link_rounded),
                  onPressed: () async {
                    await Clipboard.setData(
                        ClipboardData(text: InviteLink.message(code, duel: duel, name: name)));
                    Metrics.log(Ev.inviteCopy);
                    if (context.mounted) showSnack(context, tr('Enlace copiado. Pégalo por WhatsApp 😉'));
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Text(tr('Código: '), style: TextStyle(color: ink, fontSize: 13)),
                SelectableText(code,
                    style: TextStyle(
                        color: ink, fontWeight: FontWeight.w900, letterSpacing: 3, fontSize: 18)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

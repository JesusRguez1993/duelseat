import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../services/db.dart';
import '../services/metrics.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

/// Duelo exprés: eliges rivales y listo. Un sitio por persona, cuatro apartados (comida,
/// calidad-precio, atención y ambiente) y nombre automático. Devuelve el id del duelo.
Future<String?> expressDuelFlow(BuildContext context, {List<String> preselected = const []}) async {
  final uids = await Db.friendUids();
  final friends = (await Future.wait(uids.map(ProfileCache.get))).whereType<UserProfile>().toList()
    ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));
  if (!context.mounted) return null;
  final picked = <String>{...preselected};
  final go = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('⚡', style: TextStyle(fontSize: 40), textAlign: TextAlign.center),
                Text(tr('Duelo exprés'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(
                  tr('Cada uno propone un sitio, vais juntos y puntuáis comida, calidad-precio, '
                      'atención y ambiente. Gana quien elija mejor.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 16),
                Text(tr('¿A quién retas?'), style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                if (friends.isEmpty)
                  Text(tr('Aún no tienes amigos en la app: crea el duelo y comparte el enlace.'),
                      style: TextStyle(color: AppColors.muted))
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final f in friends)
                        FilterChip(
                          avatar: ProfileAvatar(profile: f, name: f.alias, radius: 12),
                          label: Text(f.alias),
                          selected: picked.contains(f.uid),
                          onSelected: (v) => set(() {
                            if (v && picked.length >= 9) return;
                            v ? picked.add(f.uid) : picked.remove(f.uid);
                          }),
                        ),
                    ],
                  ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
                  onPressed: () => Navigator.pop(ctx, true),
                  icon: const Icon(Icons.bolt_rounded),
                  label: Text(picked.isEmpty ? tr('Crear y compartir enlace') : tr('¡Al lío!')),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  if (go != true || !context.mounted) return null;
  try {
    final id = await Db.createExpressDuel(picked.toList());
    Metrics.log(Ev.duelAction, {'a': 'express', 'n': picked.length});
    return id;
  } catch (e) {
    if (context.mounted) showSnack(context, trf('No se pudo crear: {0}', [e]));
    return null;
  }
}

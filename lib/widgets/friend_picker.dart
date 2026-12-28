import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../theme.dart';
import 'avatar.dart';
import 'common.dart';
import '../l10n/i18n.dart';

/// Quita tildes y pasa a minúsculas, para buscar "jose" y encontrar "José".
String foldText(String s) {
  const from = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const to = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

/// Elegir amigos sin listas infinitas: arriba los elegidos (con su ×), un buscador y unos
/// pocos resultados. Con pocos amigos (6 o menos) se ven todos directamente.
class FriendPicker extends StatefulWidget {
  final List<UserProfile> friends;

  /// Se modifica en el sitio; [onChanged] avisa para repintar lo que dependa de él.
  final Set<String> selected;
  final VoidCallback? onChanged;
  final int? max;
  final String? maxMessage;
  final String hint;

  const FriendPicker({
    super.key,
    required this.friends,
    required this.selected,
    this.onChanged,
    this.max,
    this.maxMessage,
    this.hint = 'Busca a un amigo',
  });

  @override
  State<FriendPicker> createState() => _FriendPickerState();
}

class _FriendPickerState extends State<FriendPicker> {
  final _q = TextEditingController();
  bool _all = false;

  static const _few = 6;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _toggle(UserProfile f) {
    final sel = widget.selected;
    if (sel.contains(f.uid)) {
      sel.remove(f.uid);
    } else {
      if (widget.max != null && sel.length >= widget.max!) {
        if (widget.maxMessage != null) showSnack(context, widget.maxMessage!);
        return;
      }
      sel.add(f.uid);
    }
    setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final friends = widget.friends;
    final sel = widget.selected;
    final byUid = {for (final f in friends) f.uid: f};
    final picked = [for (final u in sel) if (byUid[u] != null) byUid[u]!];

    // Pocos amigos: todos a la vista, como siempre.
    if (friends.length <= _few) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in friends)
            FilterChip(
              avatar: ProfileAvatar(profile: f, name: f.alias, radius: 12),
              label: Text(f.alias),
              selected: sel.contains(f.uid),
              onSelected: (_) => _toggle(f),
            ),
        ],
      );
    }

    final q = foldText(_q.text.trim());
    final matches = friends.where((f) => q.isEmpty || foldText(f.alias).contains(q)).toList();
    final shown = (q.isEmpty && !_all) ? matches.take(_few).toList() : matches.take(40).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (picked.isNotEmpty) ...[
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in picked)
                InputChip(
                  avatar: ProfileAvatar(profile: f, name: f.alias, radius: 12),
                  label: Text(f.alias),
                  selected: true,
                  showCheckmark: false,
                  onDeleted: () => _toggle(f),
                  deleteButtonTooltipMessage: tr('Quitar'),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        TextField(
          controller: _q,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: tr(widget.hint),
            suffixIcon: _q.text.isEmpty
                ? null
                : IconButton(
                    tooltip: tr('Borrar'),
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_q.clear),
                  ),
          ),
        ),
        const SizedBox(height: 4),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(trf('Nadie se llama "{0}" entre tus amigos.', [_q.text.trim()]),
                style: TextStyle(color: AppColors.muted, fontSize: 13)),
          ),
        for (final f in shown)
          CheckboxListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            value: sel.contains(f.uid),
            secondary: ProfileAvatar(profile: f, name: f.alias, radius: 16),
            title: Text(f.alias),
            onChanged: (_) => _toggle(f),
          ),
        if (q.isEmpty && matches.length > _few)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? tr('Ver menos') : trf('Ver todos ({0})', [matches.length])),
          ),
      ],
    );
  }
}

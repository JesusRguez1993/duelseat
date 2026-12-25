import 'package:flutter/material.dart';

import '../models/category.dart';
import '../l10n/i18n.dart';

/// Hoja para cambiar los apartados de un duelo que aún no ha empezado.
Future<List<RatingCategory>?> editCategories(
    BuildContext context, List<RatingCategory> current) {
  final defaultIds = {for (final c in defaultCategories) c.id};
  final selected = {for (final c in current) c.id};
  final custom = [for (final c in current) if (!defaultIds.contains(c.id)) c];
  final ctrl = TextEditingController();

  return showModalBottomSheet<List<RatingCategory>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        List<RatingCategory> result() => [
              ...defaultCategories.where((c) => selected.contains(c.id)),
              ...custom.where((c) => selected.contains(c.id)),
            ];
        void add() {
          final name = ctrl.text.trim();
          if (name.isEmpty || result().length >= 15) return;
          final c = RatingCategory('c${DateTime.now().millisecondsSinceEpoch}', name);
          setState(() {
            custom.add(c);
            selected.add(c.id);
            ctrl.clear();
          });
        }

        Widget tile(RatingCategory c, {bool own = false}) => CheckboxListTile(
              dense: true,
              value: selected.contains(c.id),
              title: Text(c.name,
                  style: TextStyle(
                      fontWeight: selected.contains(c.id) ? FontWeight.w700 : FontWeight.w400)),
              subtitle: own ? Text(tr('Apartado propio')) : (c.hint == null ? null : Text(c.hint!)),
              controlAffinity: ListTileControlAffinity.leading,
              onChanged: (v) => setState(() => v == true ? selected.add(c.id) : selected.remove(c.id)),
            );

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Text(trf('Apartados a puntuar · {0} marcados', [result().length]),
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final c in defaultCategories) tile(c),
                        for (final c in custom) tile(c, own: true),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: ctrl,
                                  maxLength: 30,
                                  textCapitalization: TextCapitalization.sentences,
                                  onSubmitted: (_) => add(),
                                  decoration: InputDecoration(
                                    labelText: tr('Añadir apartado propio'),
                                    counterText: '',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton.filledTonal(onPressed: add, icon: const Icon(Icons.add)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: result().isEmpty ? null : () => Navigator.pop(ctx, result()),
                        child: Text(tr('Guardar apartados')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

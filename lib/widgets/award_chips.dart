import 'package:flutter/material.dart';

import '../services/awards.dart';
import '../l10n/i18n.dart';
import '../theme.dart';

/// Distinciones de la ficha (Michelin, Repsol), discretas: una etiqueta por línea.
class AwardChips extends StatelessWidget {
  final String id;
  final EdgeInsets padding;
  const AwardChips(this.id, {super.key, this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 2)});

  @override
  Widget build(BuildContext context) {
    if (id.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<void>(
      future: Awards.load(),
      builder: (context, _) {
        final list = Awards.of(id);
        if (list.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, a) in list.indexed)
                Container(
                  margin: EdgeInsets.only(top: i == 0 ? 0 : 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: a.$1 == 'm' ? AppColors.lavender : AppColors.peachSoft,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(Awards.label(a),
                      style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: a.$1 == 'm' ? AppColors.lavenderInk : AppColors.peachInk)),
                ),
            ],
          ),
        );
      },
    );
  }
}


/// Filtro de guías: un desplegable (Cualquiera / MICHELIN / Repsol) y, al elegir una,
/// al lado las estrellas o soles (1, 2 o 3; ninguno marcado = cualquier nivel).
class GuideFilter extends StatelessWidget {
  final String? guide;
  final int? level;
  final void Function(String? guide, int? level) onChanged;
  const GuideFilter({super.key, required this.guide, required this.level, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final icon = guide == 'm' ? '⭐' : '☀️';
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DropdownButton<String?>(
          value: guide,
          isDense: true,
          underline: const SizedBox.shrink(),
          borderRadius: BorderRadius.circular(14),
          items: [
            DropdownMenuItem(value: null, child: Text(tr('Cualquiera'))),
            const DropdownMenuItem(value: 'm', child: Text('⭐ MICHELIN')),
            const DropdownMenuItem(value: 'r', child: Text('☀️ Repsol')),
          ],
          onChanged: (g) => onChanged(g, null),
        ),
        if (guide != null)
          for (final n in [1, 2, 3])
            ChoiceChip(
              label: Text(icon * n),
              visualDensity: VisualDensity.compact,
              selected: level == n,
              onSelected: (_) => onChanged(guide, level == n ? null : n),
            ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../services/awards.dart';
import '../theme.dart';

/// Distinciones de la ficha (Michelin, Repsol), discretas: una línea de etiquetas.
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
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in list)
                Container(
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

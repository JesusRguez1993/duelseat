import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/category.dart';
import '../theme.dart';
import '../utils/format.dart';
import 'common.dart';
import 'star_rating.dart';
import '../l10n/i18n.dart';

/// "Media DuelsEat": media anónima de todos los usuarios para un restaurante.
/// Solo existe si lo han valorado al menos 5 personas (lo calcula el proceso diario).
class CommunityScore extends StatelessWidget {
  final String osmId;
  const CommunityScore(this.osmId, {super.key});

  static String docId(String osmId) => osmId.replaceAll('/', '_');

  @override
  Widget build(BuildContext context) {
    if (osmId.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance
          .collection('restaurantStats')
          .doc(docId(osmId))
          .get(),
      builder: (context, snap) {
        final m = snap.data?.data();
        if (m == null) return const SizedBox.shrink();
        final cats = Map<String, dynamic>.from((m['categories'] as Map?) ?? const {});
        final people = (m['people'] as num?)?.toInt() ?? 0;
        final overall = (m['overall'] as num?)?.toDouble();
        final group = (m['avgGroupSize'] as num?)?.toDouble();
        final names = {for (final c in defaultCategories) c.id: c.name};
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.lavender,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(tr('Media DuelsEat'),
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ),
                  ScoreBadge(overall),
                ],
              ),
              Text(
                [
                  '$people personas',
                  if (group != null) 'grupos de ${fmtScore(group)} de media',
                ].join(' · '),
                style: TextStyle(color: AppColors.lavenderInk, fontSize: 13),
              ),
              const SizedBox(height: 8),
              for (final e in cats.entries)
                if (e.value is num && names.containsKey(e.key))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Expanded(child: Text(names[e.key]!, style: const TextStyle(fontSize: 13))),
                        StarRating(value: (e.value as num).toDouble(), size: 16),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: 28,
                          child: Text(fmtScore((e.value as num).toDouble()),
                              textAlign: TextAlign.end,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        );
      },
    );
  }
}

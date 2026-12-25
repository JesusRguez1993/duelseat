import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../widgets/common.dart';
import '../widgets/star_rating.dart';
import '../l10n/i18n.dart';

/// Pantalla para puntuar un restaurante por apartados.
/// Devuelve `Map<String, double?>` (null = No aplica) con Navigator.pop.
class RateScreen extends StatefulWidget {
  final String restaurantName;
  final List<RatingCategory> categories;
  final Map<String, double?>? initial;
  final String? note;

  const RateScreen({
    super.key,
    required this.restaurantName,
    required this.categories,
    this.initial,
    this.note,
  });

  @override
  State<RateScreen> createState() => _RateScreenState();
}

class _RateScreenState extends State<RateScreen> {
  /// Clave ausente = sin tocar; clave con null = No aplica.
  late final Map<String, double?> _scores = {...?widget.initial};

  void _save() {
    final result = {
      for (final c in widget.categories) c.id: _scores[c.id],
    };
    if (result.values.every((v) => v == null)) {
      showSnack(context, tr('Pon nota al menos a un apartado.'));
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final avg = averageOf(widget.categories.map((c) => _scores[c.id]));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Valorar'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(widget.restaurantName,
                        style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  ScoreBadge(avg, big: true),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('Toca o desliza sobre las estrellas (admite medias). '
                'Marca "No aplica" si no procede, por ejemplo si no pedisteis postre.'),
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (widget.note != null) ...[
                const SizedBox(height: 8),
                Text(widget.note!,
                    style: t.bodySmall?.copyWith(color: scheme.primary)),
              ],
              const SizedBox(height: 12),
              for (final c in widget.categories) _row(c),
            ],
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: _save,
            child: Text(tr('Guardar valoración')),
          ),
        ),
      ),
    );
  }

  Widget _row(RatingCategory c) {
    final t = Theme.of(context).textTheme;
    final touched = _scores.containsKey(c.id);
    final value = _scores[c.id];
    final na = touched && value == null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(c.label,
                      style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ),
                Text(
                  na ? tr('N/A') : (value == null ? '' : value.toStringAsFixed(1).replaceAll('.', ',')),
                  style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            if (c.hintLabel != null)
              Text(c.hintLabel!,
                  style: t.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                StarRating(
                  value: value,
                  size: 34,
                  dimmed: na,
                  onChanged: (v) => setState(() => _scores[c.id] = v),
                ),
                FilterChip(
                  label: Text(tr('No aplica')),
                  selected: na,
                  onSelected: (sel) => setState(() {
                    if (sel) {
                      _scores[c.id] = null;
                    } else {
                      _scores.remove(c.id);
                    }
                  }),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../logic/stats.dart';
import '../models/category.dart';
import '../widgets/common.dart';
import '../widgets/star_rating.dart';
import '../l10n/i18n.dart';

/// Pantalla para puntuar un restaurante. Primero una nota general (rápido); "Dar más
/// detalle" abre los apartados, primero los esenciales. La nota general se aplica a los
/// apartados que no toques, así las medias siguen funcionando igual.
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
  double? _general;
  late bool _detail = (widget.initial ?? const {}).isNotEmpty;
  bool _extras = false;

  static const _essentialIds = {'comida', 'calidad_precio', 'atencion', 'ambiente'};

  List<RatingCategory> get _essentials =>
      widget.categories.where((c) => _essentialIds.contains(c.id) || c.id.startsWith('c')).toList();
  List<RatingCategory> get _others =>
      widget.categories.where((c) => !_essentialIds.contains(c.id) && !c.id.startsWith('c')).toList();

  static String _face(double v) => v >= 4.5
      ? '😍'
      : v >= 3.5
          ? '🙂'
          : v >= 2.5
              ? '😐'
              : v >= 1.5
                  ? '😕'
                  : '😖';

  /// Apartado sin tocar: los esenciales toman la nota general; los demás (postres,
  /// espera…), "No aplica", salvo que solo haya apartados de esos.
  double? _fallback(RatingCategory c) =>
      _essentials.contains(c) || _essentials.isEmpty ? _general : null;

  void _save() {
    final result = {
      for (final c in widget.categories)
        c.id: _scores.containsKey(c.id) ? _scores[c.id] : _fallback(c),
    };
    if (result.values.every((v) => v == null)) {
      showSnack(context, tr('Pon una nota general o a algún apartado.'));
      return;
    }
    Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final avg = averageOf(widget.categories.map((c) => _scores.containsKey(c.id) ? _scores[c.id] : _fallback(c)));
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
              // Nota general: lo rápido.
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    children: [
                      Text(tr('¿Qué tal en general?'),
                          style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          StarRating(
                            value: _general,
                            size: 44,
                            onChanged: (v) => setState(() => _general = v),
                          ),
                          const SizedBox(width: 10),
                          Text(_general == null ? '' : _face(_general!), style: const TextStyle(fontSize: 30)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _general == null
                            ? tr('Con esto basta. Si quieres, abajo puedes afinar por apartados.')
                            : tr('Cuenta para comida, calidad-precio, atención y ambiente si no los tocas.'),
                        textAlign: TextAlign.center,
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: () => setState(() => _detail = !_detail),
                icon: Icon(_detail ? Icons.expand_less_rounded : Icons.tune_rounded),
                label: Text(_detail ? tr('Ocultar el detalle') : trf('Dar más detalle ({0} apartados)', [widget.categories.length])),
              ),
              if (_detail) ...[
                for (final c in _essentials) _row(c),
                if (_others.isNotEmpty) ...[
                  TextButton.icon(
                    onPressed: () => setState(() => _extras = !_extras),
                    icon: Icon(_extras ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                    label: Text(_extras ? tr('Menos apartados') : trf('Más apartados ({0}): bebida, postres, espera…', [_others.length])),
                  ),
                  if (_extras || _others.any((c) => _scores.containsKey(c.id)))
                    for (final c in _others) _row(c),
                ],
              ],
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

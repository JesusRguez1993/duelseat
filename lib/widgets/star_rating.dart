import 'package:flutter/material.dart';

const Color kStarColor = Color(0xFFF59F00);

/// Cinco estrellas con medias. Si [onChanged] no es null se puede tocar o
/// deslizar para cambiar el valor (de 0 a 5 en pasos de 0,5).
class StarRating extends StatelessWidget {
  final double? value;
  final double size;
  final ValueChanged<double>? onChanged;
  final bool dimmed;

  const StarRating({
    super.key,
    required this.value,
    this.size = 30,
    this.onChanged,
    this.dimmed = false,
  });

  void _update(double dx) {
    final raw = dx / size;
    double v;
    if (raw < 0.2) {
      v = 0;
    } else {
      v = (raw * 2).ceil() / 2;
    }
    onChanged!(v.clamp(0, 5).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final off = Theme.of(context).colorScheme.outlineVariant;
    final v = value ?? 0;
    final stars = Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (i) {
        final IconData icon;
        if (value != null && v >= i + 1) {
          icon = Icons.star_rounded;
        } else if (value != null && v >= i + 0.5) {
          icon = Icons.star_half_rounded;
        } else {
          icon = Icons.star_outline_rounded;
        }
        return Icon(
          icon,
          size: size,
          color: dimmed || value == null ? off : kStarColor,
        );
      }),
    );
    if (onChanged == null) return stars;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _update(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => _update(d.localPosition.dx),
        child: stars,
      ),
    );
  }
}

import 'dart:math';

import 'package:flutter/material.dart';

import '../theme.dart';
import '../l10n/i18n.dart';

/// Pantalla de carga: el nombre como protagonista y un tenedor y una cuchara
/// chocando en bucle (igual que la carga inicial de la web).
class BrandSplash extends StatefulWidget {
  const BrandSplash({super.key});

  @override
  State<BrandSplash> createState() => _BrandSplashState();
}

class _BrandSplashState extends State<BrandSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.aubergine,
      body: Center(
        child: Semantics(
          label: tr('Cargando DuelsEat'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(text: tr('Duels'), style: TextStyle(color: Colors.white)),
                  TextSpan(text: tr('Eat'), style: TextStyle(color: AppColors.peach)),
                ]),
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.5,
                      height: 1,
                    ),
              ),
              const SizedBox(height: 12),
              Text(
                tr('¿Quién elige mejor dónde comer?'),
                style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 15),
              ),
              const SizedBox(height: 28),
              SizedBox(
                width: 132,
                height: 143,
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (context, _) =>
                      CustomPaint(painter: _ClashPainter(_c.value)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Interpola por tramos (t, valor).
double _keyframes(double t, List<(double, double)> k) {
  for (var i = 0; i < k.length - 1; i++) {
    final (t0, v0) = k[i];
    final (t1, v1) = k[i + 1];
    if (t >= t0 && t <= t1) {
      final x = t1 == t0 ? 0.0 : (t - t0) / (t1 - t0);
      final e = Curves.easeInOutCubic.transform(x);
      return v0 + (v1 - v0) * e;
    }
  }
  return k.last.$2;
}

class _ClashPainter extends CustomPainter {
  final double t;
  _ClashPainter(this.t);

  static const _deg = pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    // Lienzo de diseño 120x130, escalado al tamaño disponible.
    final s = size.width / 120;
    canvas.scale(s, s);

    final angle = _keyframes(t, const [
      (0, 30),
      (0.45, 30),
      (0.60, -9),
      (0.72, 3),
      (1, 30),
    ]);
    final spark = t < 0.56
        ? 0.0
        : t < 0.62
            ? (t - 0.56) / 0.06
            : t < 0.85
                ? 1 - (t - 0.62) / 0.23
                : 0.0;

    final peach = Paint()..color = AppColors.peach;
    final mint = Paint()..color = AppColors.mint;

    // Tenedor (gira sobre su base).
    canvas.save();
    canvas.translate(32, 118);
    canvas.rotate(-angle * _deg);
    canvas.translate(-32, -118);
    RRect r(double x, double y, double w, double h, double rad) =>
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(rad));
    canvas.drawRRect(r(28, 56, 8, 64, 4), peach);
    canvas.drawRRect(r(19, 46, 26, 13, 5), peach);
    canvas.drawRRect(r(19, 18, 5.5, 32, 2.75), peach);
    canvas.drawRRect(r(29.25, 18, 5.5, 32, 2.75), peach);
    canvas.drawRRect(r(39.5, 18, 5.5, 32, 2.75), peach);
    canvas.restore();

    // Cuchara.
    canvas.save();
    canvas.translate(88, 118);
    canvas.rotate(angle * _deg);
    canvas.translate(-88, -118);
    canvas.drawOval(Rect.fromCenter(center: const Offset(88, 36), width: 28, height: 38), mint);
    canvas.drawRRect(r(84, 52, 8, 68, 4), mint);
    canvas.restore();

    // Chispa del choque.
    if (spark > 0) {
      final p = Paint()
        ..color = AppColors.mint.withValues(alpha: spark.clamp(0, 1))
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      final grow = 0.4 + (1 - spark) * 0.8;
      const c = Offset(60, 20);
      for (final (a, b) in const [
        (Offset(60, 4), Offset(60, -8)),
        (Offset(46, 8), Offset(38, -2)),
        (Offset(74, 8), Offset(82, -2)),
        (Offset(44, 20), Offset(34, 20)),
        (Offset(76, 20), Offset(86, 20)),
      ]) {
        canvas.drawLine(c + (a - c) * grow, c + (b - c) * grow, p);
      }
    }
  }

  @override
  bool shouldRepaint(_ClashPainter old) => old.t != t;
}

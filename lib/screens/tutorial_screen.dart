import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/i18n.dart';
import '../services/db.dart';
import '../theme.dart';
import '../utils/nav.dart';

/// Puntos de la app que señala la guía. Cada pantalla pone su clave en el botón.
class TourKeys {
  TourKeys._();
  static final search = GlobalKey(debugLabel: 'tour-search');
  static final terraces = GlobalKey(debugLabel: 'tour-terraces');
  static final avatar = GlobalKey(debugLabel: 'tour-avatar');
  static final duelFab = GlobalKey(debugLabel: 'tour-duel-fab');
  static final wantFab = GlobalKey(debugLabel: 'tour-want-fab');
  static final friendFab = GlobalKey(debugLabel: 'tour-friend-fab');
  static final nav = List.generate(5, (i) => GlobalKey(debugLabel: 'tour-nav-$i'));
}

class _Step {
  final GlobalKey Function() target;
  final String text;

  /// Si hay que tocar el botón resaltado: qué hace al tocarlo (cambiar de pestaña).
  final VoidCallback? onTap;

  /// Pestaña que tiene que estar abierta en este paso.
  final int tab;
  const _Step(this.target, this.text, {this.onTap, required this.tab});
}

final _steps = <_Step>[
  _Step(() => TourKeys.search, 'Busca cualquier restaurante: ves su ficha, lo guardas o le pones nota.', tab: Tabs.home),
  _Step(() => TourKeys.terraces, 'Aquí ves qué terrazas tienen sol (o sombra) ahora mismo cerca de ti.', tab: Tabs.home),
  _Step(() => TourKeys.nav[Tabs.duels], 'Toca "Duelos".', onTap: () => homeTab.value = Tabs.duels, tab: Tabs.home),
  _Step(() => TourKeys.duelFab,
      'Crea un duelo: cada uno propone un sitio, vais y puntuáis en secreto. Al final se ve quién elige mejor.',
      tab: Tabs.duels),
  _Step(() => TourKeys.nav[Tabs.sites], 'Ahora toca "Mis sitios".',
      onTap: () => homeTab.value = Tabs.sites, tab: Tabs.duels),
  _Step(() => TourKeys.wantFab,
      'Guarda aquí los sitios a los que quieres ir. Cuando vayas, pulsa "He ido" y ponle nota.',
      tab: Tabs.sites),
  _Step(() => TourKeys.nav[Tabs.friends], 'Toca "Amigos".',
      onTap: () => homeTab.value = Tabs.friends, tab: Tabs.sites),
  _Step(() => TourKeys.friendFab,
      'Añade a tus amigos por su alias o su email. Sin amigos no hay duelos: ¡invita a alguien!',
      tab: Tabs.friends),
  _Step(() => TourKeys.nav[Tabs.home], 'Vuelve a "Inicio".', onTap: () => homeTab.value = Tabs.home, tab: Tabs.friends),
  _Step(() => TourKeys.avatar,
      'En tu perfil tienes esta guía ("Ver la guía") para repasarla cuando quieras. ¡A comer!',
      tab: Tabs.home),
];

/// Guía sobre la propia app: oscurece la pantalla, resalta un botón y lo explica con un
/// globo; en algunos pasos hay que tocar el botón para seguir. Se enseña una vez a cada
/// persona (también a quien ya estaba registrado) y se repite desde Perfil → "Ver la guía".
class Tutorial {
  Tutorial._();

  /// Versión de la guía: al cambiarla mucho, subir el número para enseñarla otra vez.
  static const _version = 2;
  static bool _checked = false;
  static OverlayEntry? _entry;

  static bool get _skipForTests =>
      kIsWeb && (Uri.base.queryParameters.containsKey('shots') || Uri.base.queryParameters.containsKey('notour'));

  /// La abre si esta persona aún no la ha visto (como mucho una vez por sesión).
  static Future<void> maybeShow(BuildContext context) async {
    if (_checked || _skipForTests) return;
    _checked = true;
    try {
      final ref = Db.userRef(Db.uid).collection('private').doc('tutorial');
      final seen = ((await ref.get()).data()?['seen'] as num?)?.toInt() ?? 0;
      if (seen >= _version || !context.mounted) return;
      // Un momento para que Inicio termine de pintarse.
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (context.mounted) start(context);
    } catch (_) {}
  }

  /// Vuelve a Inicio (cerrando lo que haya abierto encima) y empieza la guía.
  static void open(BuildContext context) {
    final nav = Navigator.of(context, rootNavigator: true);
    nav.popUntil((r) => r.isFirst);
    homeTab.value = Tabs.home;
    Future<void>.delayed(const Duration(milliseconds: 450), () {
      final ctx = nav.context;
      if (ctx.mounted) start(ctx);
    });
  }

  static void start(BuildContext context) {
    if (_entry != null) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    homeTab.value = Tabs.home;
    _entry = OverlayEntry(builder: (_) => _TourOverlay(onDone: _finish));
    overlay.insert(_entry!);
  }

  static void _finish() {
    _entry?.remove();
    _entry = null;
    Db.userRef(Db.uid).collection('private').doc('tutorial').set({'seen': _version}).catchError((_) {});
  }
}

class _TourOverlay extends StatefulWidget {
  final VoidCallback onDone;
  const _TourOverlay({required this.onDone});

  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay> {
  int _i = 0;
  Rect? _rect;
  Timer? _tick;
  int _waited = 0;
  bool _skippedMsg = false;

  @override
  void initState() {
    super.initState();
    // Recalcula dónde está el botón (cambia al girar el móvil, al cargar la pantalla...).
    _tick = Timer.periodic(const Duration(milliseconds: 200), (_) => _locate());
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  _Step get _step => _steps[_i];

  void _locate() {
    if (!mounted || _skippedMsg) return;
    // Si ha tocado la pestaña de verdad (p. ej. con el lector de pantalla), se avanza.
    if (_step.onTap != null && _i + 1 < _steps.length && homeTab.value == _steps[_i + 1].tab
        && homeTab.value != _step.tab) {
      _next();
      return;
    }
    if (homeTab.value != _step.tab) homeTab.value = _step.tab;
    final box = _step.target().currentContext?.findRenderObject();
    Rect? r;
    if (box is RenderBox && box.attached && box.hasSize) {
      r = box.localToGlobal(Offset.zero) & box.size;
    }
    if (r == null) {
      // Si el botón no aparece en unos segundos (pantalla sin ese botón...), se salta el paso.
      if (++_waited > 15) _next();
    } else {
      _waited = 0;
    }
    if (r != _rect) setState(() => _rect = r);
  }

  void _next() {
    _waited = 0;
    if (_i >= _steps.length - 1) {
      widget.onDone();
      return;
    }
    setState(() {
      _i++;
      _rect = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  void _tapHole() {
    _step.onTap?.call();
    _next();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final hole = _skippedMsg ? null : _rect?.inflate(6);
    final needsTap = _step.onTap != null;
    final last = _i == _steps.length - 1;
    final t = Theme.of(context).textTheme;

    final bubble = Material(
      color: Colors.white,
      elevation: 8,
      borderRadius: BorderRadius.circular(18),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _skippedMsg
                  ? tr('Puedes ver la guía cuando quieras en Perfil → "Ver la guía".')
                  : tr(_step.text),
              style: t.bodyLarge?.copyWith(color: AppColors.aubergine, height: 1.35),
            ),
            const SizedBox(height: 6),
            Row(children: [
              if (!_skippedMsg)
                Text('${_i + 1}/${_steps.length}', style: t.labelMedium?.copyWith(color: const Color(0xFF8A7A92))),
              const Spacer(),
              if (_skippedMsg)
                FilledButton(onPressed: widget.onDone, child: Text(tr('Entendido')))
              else ...[
                if (!last)
                  TextButton(onPressed: () => setState(() => _skippedMsg = true), child: Text(tr('Saltar'))),
                if (needsTap)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, left: 4),
                    child: Text(tr('Toca el botón 👆'),
                        style: t.labelLarge?.copyWith(color: const Color(0xFF5B2A6E))),
                  )
                else
                  FilledButton(onPressed: _next, child: Text(last ? tr('¡Listo!') : tr('Siguiente'))),
              ],
            ]),
          ],
        ),
      ),
    );

    // El globo va debajo del botón si el botón está arriba, y encima si está abajo.
    final width = (size.width - 32).clamp(200.0, 340.0);
    double left = (size.width - width) / 2;
    double? top = size.height * .38, bottom;
    if (hole != null) {
      left = (hole.center.dx - width / 2).clamp(16.0, size.width - width - 16);
      if (hole.center.dy < size.height / 2) {
        top = hole.bottom + 14;
      } else {
        top = null;
        bottom = size.height - hole.top + 14;
      }
    }

    return Material(
      type: MaterialType.transparency,
      // Con lector de pantalla solo se "ve" la guía, no la app de debajo.
      child: BlockSemantics(child: Stack(children: [
        // Velo oscuro con un hueco en el botón. Los toques fuera del hueco no hacen nada.
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (hole != null && hole.contains(d.globalPosition)) _tapHole();
            },
            child: CustomPaint(painter: _HolePainter(hole)),
          ),
        ),
        if (hole != null) Positioned.fromRect(rect: hole, child: const IgnorePointer(child: _Pulse())),
        // El hueco como botón accesible (lector de pantalla). No captura toques normales.
        if (hole != null && needsTap)
          Positioned.fromRect(
            rect: hole,
            child: Semantics(button: true, label: tr('Botón resaltado'), onTap: _tapHole, child: const SizedBox.expand()),
          ),
        Positioned(left: left, top: top, bottom: bottom, width: width, child: bubble),
      ])),
    );
  }
}

class _HolePainter extends CustomPainter {
  final Rect? hole;
  _HolePainter(this.hole);

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Path()..addRect(Offset.zero & size);
    final path = hole == null
        ? bg
        : Path.combine(PathOperation.difference, bg,
            Path()..addRRect(RRect.fromRectAndRadius(hole!, const Radius.circular(18))));
    canvas.drawPath(path, Paint()..color = const Color(0xB31A0D20));
  }

  @override
  bool shouldRepaint(_HolePainter old) => old.hole != hole;
}

/// Borde que late alrededor del botón resaltado.
class _Pulse extends StatefulWidget {
  const _Pulse();

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.peach.withValues(alpha: .55 + .45 * _c.value), width: 3),
          ),
        ),
      );
}

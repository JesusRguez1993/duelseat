import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/i18n.dart';
import '../services/db.dart';
import '../theme.dart';

/// Guía de bienvenida: se enseña una vez a cada persona (también a quien ya estaba
/// registrado) y siempre se puede volver a ver desde Perfil → "Ver la guía".
class Tutorial {
  Tutorial._();

  /// Versión de la guía: si se amplía mucho, subir el número para enseñarla otra vez.
  static const _version = 1;
  static bool _checked = false;

  static bool get _skipForTests =>
      kIsWeb && (Uri.base.queryParameters.containsKey('shots') || Uri.base.queryParameters.containsKey('notour'));

  /// La abre si esta persona aún no la ha visto (una vez por sesión como mucho).
  static Future<void> maybeShow(BuildContext context) async {
    if (_checked || _skipForTests) return;
    _checked = true;
    try {
      final ref = Db.userRef(Db.uid).collection('private').doc('tutorial');
      final seen = ((await ref.get()).data()?['seen'] as num?)?.toInt() ?? 0;
      if (seen >= _version || !context.mounted) return;
      await open(context);
    } catch (_) {}
  }

  static Future<void> open(BuildContext context) async {
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const TutorialScreen(),
    ));
  }

  static void markSeen() {
    Db.userRef(Db.uid).collection('private').doc('tutorial').set({'seen': _version}).catchError((_) {});
  }
}

class _Step {
  final String emoji;
  final String title;
  final String body;
  final List<String> tips;
  const _Step(this.emoji, this.title, this.body, [this.tips = const []]);
}

const _steps = <_Step>[
  _Step('👋', '¡Bienvenido a DuelsEat!',
      'Tus restaurantes, con tu gente. Te lo enseñamos en un minuto.',
      ['Guarda y puntúa sitios', 'Listas con tu pareja o amigos', 'Duelos: ¿quién elige mejor?']),
  _Step('🔖', 'Mis sitios',
      'Busca un restaurante y márcalo como "Quiero ir". Cuando vayas, pulsa "He ido" y ponle nota.',
      ['Puntúas de 0 a 5 estrellas (admite medias)', 'Tus notas son solo tuyas']),
  _Step('☀️', 'Explorar y terrazas al sol',
      'En Inicio tienes recomendaciones según tus gustos y las terrazas con sol (o sombra) ahora mismo cerca de ti.',
      ['Mueve la hora para ver el sol de otro momento', 'Filtra por guías: Michelin y Repsol']),
  _Step('📝', 'Listas compartidas',
      'Crea una lista con tu pareja o tus amigos y apuntad juntos los sitios a los que queréis ir.',
      ['Cada uno marca "Quiero ir" y "He ido"', 'Invita con un enlace']),
  _Step('⚔️', 'Duelos',
      'Cada uno propone un sitio, vais a todos y puntuáis en secreto. Al final se descubren las notas y se ve quién elige mejor.',
      ['Duelo exprés: listo en dos toques', 'El que pierde paga el premio 😉']),
  _Step('👥', 'Amigos',
      'Añade a tus amigos por su alias o su email, o mándales tu enlace de invitación desde Amigos.',
      ['Sin amigos no hay duelos: ¡invita a alguien!']),
  _Step('🎉', '¡Listo!',
      'Puedes volver a ver esta guía cuando quieras en Perfil → "Ver la guía".'),
];

class TutorialScreen extends StatefulWidget {
  const TutorialScreen({super.key});

  @override
  State<TutorialScreen> createState() => _TutorialScreenState();
}

class _TutorialScreenState extends State<TutorialScreen> {
  final _page = PageController();
  int _i = 0;

  bool get _last => _i == _steps.length - 1;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _close({required bool skipped}) {
    Tutorial.markSeen();
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.of(context).pop();
    if (skipped) {
      messenger?.showSnackBar(SnackBar(
        content: Text(tr('Puedes ver la guía cuando quieras en Perfil → "Ver la guía".')),
        duration: const Duration(seconds: 5),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(trf('Guía · {0} de {1}', [_i + 1, _steps.length])),
        actions: [
          if (!_last)
            TextButton(onPressed: () => _close(skipped: true), child: Text(tr('Saltar'))),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _page,
                    itemCount: _steps.length,
                    onPageChanged: (i) => setState(() => _i = i),
                    itemBuilder: (_, i) {
                      final s = _steps[i];
                      return ListView(
                        padding: const EdgeInsets.fromLTRB(28, 24, 28, 12),
                        children: [
                          Center(
                            child: Container(
                              width: 132,
                              height: 132,
                              decoration: BoxDecoration(color: AppColors.peachSoft, shape: BoxShape.circle),
                              alignment: Alignment.center,
                              child: Text(s.emoji, style: const TextStyle(fontSize: 64)),
                            ),
                          ),
                          const SizedBox(height: 28),
                          Text(tr(s.title),
                              textAlign: TextAlign.center,
                              style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 12),
                          Text(tr(s.body), textAlign: TextAlign.center, style: t.bodyLarge),
                          if (s.tips.isNotEmpty) ...[
                            const SizedBox(height: 20),
                            for (final tip in s.tips)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                child: Row(children: [
                                  Icon(Icons.check_circle_rounded, size: 20, color: AppColors.mintInk),
                                  const SizedBox(width: 10),
                                  Expanded(child: Text(tr(tip), style: t.bodyMedium)),
                                ]),
                              ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var k = 0; k < _steps.length; k++)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: k == _i ? 18 : 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: k == _i ? cs.primary : cs.outlineVariant,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                  child: Row(children: [
                    if (_i > 0)
                      TextButton(
                        onPressed: () => _page.previousPage(
                            duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                        child: Text(tr('Atrás')),
                      ),
                    const Spacer(),
                    FilledButton(
                      onPressed: _last
                          ? () => _close(skipped: false)
                          : () => _page.nextPage(
                              duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                      child: Text(_last ? tr('¡A comer!') : tr('Siguiente')),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


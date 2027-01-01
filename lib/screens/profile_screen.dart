import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../models/profile.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import '../utils/nav.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../theme.dart';
import '../utils/legal.dart';
import 'admin_metrics_screen.dart';
import 'profile_edit_screen.dart';
import '../l10n/i18n.dart';
import 'tutorial_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final Stream<UserProfile?> _stream = Db.profileStream(Db.uid);
  late final Stream<UserProfile?> _barStream = Db.profileStream(Db.uid);
  late final Stream<bool> _optOut = Db.statsOptOutStream();
  late final Future<bool> _isAdmin = Db.isAdmin();

  Future<void> _deleteAccount() async {
    final ok = await confirmDialog(
      context,
      title: tr('Eliminar cuenta'),
      message: tr('Se borrarán tu cuenta, tu perfil, tus amistades y todo lo que te identifica. '
          'Si tu email está verificado, tus notas y visitas se guardarán de forma anónima '
          '(sin tu nombre ni tus textos) para que sigan contando en la Media DuelsEat. '
          'No se puede deshacer.'),
      confirm: tr('Eliminar'),
      destructive: true,
    );
    if (!ok || !mounted) return;
    String? password;
    if (!AuthService.usesGoogle) {
      password = await textDialog(context,
          title: tr('Confirma tu contraseña'), label: tr('Contraseña'), confirm: tr('Eliminar'), obscure: true);
      if (password == null) return;
    }
    try {
      await AuthService.deleteAccount(password: password);
    } catch (e) {
      if (mounted) showSnack(context, AuthService.errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = AuthService.user?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mi perfil')),
        actions: [
          StreamBuilder<UserProfile?>(
            stream: _barStream,
            builder: (context, snap) => IconButton(
              tooltip: tr('Editar perfil'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: snap.data == null
                  ? null
                  : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => ProfileEditScreen(initial: snap.data)),
                      ),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: StreamBuilder<UserProfile?>(
        stream: _stream,
        builder: (context, snap) {
          final p = snap.data;
          if (p == null) return const Center(child: CircularProgressIndicator());
          final t = Theme.of(context).textTheme;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Center(child: ProfileAvatar(profile: p, name: p.alias, radius: 52)),
                  const SizedBox(height: 12),
                  Text(p.alias,
                      textAlign: TextAlign.center,
                      style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                  if (p.city.isNotEmpty)
                    Text('📍 ${p.city}', textAlign: TextAlign.center),
                  if (p.bio.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(p.bio, textAlign: TextAlign.center),
                  ],
                  if (p.cuisines.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final c in p.cuisines) Chip(label: Text(tr(c))),
                      ],
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(email,
                      textAlign: TextAlign.center,
                      style: t.bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.outline)),
                  const SizedBox(height: 20),
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.edit_outlined),
                          title: Text(tr('Editar perfil')),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ProfileEditScreen(initial: p)),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.school_outlined),
                          title: Text(tr('Ver la guía')),
                          onTap: () => Tutorial.open(context),
                        ),
                        ListTile(
                          leading: const Icon(Icons.logout),
                          title: Text(tr('Cerrar sesión')),
                          onTap: AuthService.signOut,
                        ),
                        ListTile(
                          leading: Icon(Icons.delete_forever_outlined,
                              color: Theme.of(context).colorScheme.error),
                          title: Text(tr('Eliminar cuenta'),
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                          onTap: _deleteAccount,
                        ),
                      ],
                    ),
                  ),
                  SectionTitle(tr('Apariencia')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: ValueListenableBuilder<String>(
                        valueListenable: themeSetting,
                        builder: (context, v, _) => SegmentedButton<String>(
                          segments: [
                            ButtonSegment(value: 'light', label: Text(tr('Claro')), icon: Icon(Icons.light_mode_outlined)),
                            ButtonSegment(value: 'dark', label: Text(tr('Oscuro')), icon: Icon(Icons.dark_mode_outlined)),
                            ButtonSegment(value: 'system', label: Text(tr('Auto')), icon: Icon(Icons.brightness_auto_outlined)),
                          ],
                          selected: {v},
                          onSelectionChanged: (s) {
                            themeSetting.value = s.first;
                            Db.setTheme(s.first).catchError((_) {});
                          },
                        ),
                      ),
                    ),
                  ),
                  SectionTitle(tr('Idioma')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: ValueListenableBuilder<String>(
                        valueListenable: I18n.setting,
                        builder: (context, v, _) => SegmentedButton<String>(
                          segments: [
                            for (final e in I18n.names.entries)
                              ButtonSegment(value: e.key, label: Text(e.key == 'auto' ? tr(e.value) : e.value)),
                          ],
                          selected: {v},
                          onSelectionChanged: (s) => I18n.setting.value = s.first,
                        ),
                      ),
                    ),
                  ),
                  SectionTitle(tr('Privacidad')),
                  Card(
                    child: Column(
                      children: [
                        StreamBuilder<bool>(
                          stream: _optOut,
                          builder: (context, s) => SwitchListTile(
                            secondary: const Icon(Icons.insights_outlined),
                            title: Text(tr('Contribuir a las medias anónimas')),
                            subtitle: Text(
                                tr('Tus notas cuentan en la "Media DuelsEat" de cada restaurante, '
                                'siempre mezcladas con las de al menos 5 personas.')),
                            value: !(s.data ?? false),
                            onChanged: s.hasData
                                ? (v) => Db.setStatsOptOut(!v)
                                : null,
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.privacy_tip_outlined),
                          title: Text(tr('Política de privacidad')),
                          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                          onTap: () => openLegal('privacidad'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(tr('Condiciones de uso')),
                          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                          onTap: () => openLegal('terminos'),
                        ),
                        ListTile(
                          leading: const Icon(Icons.info_outline_rounded),
                          title: Text(tr('De dónde salen los datos')),
                          subtitle: Text(tr('Catálogo, terrazas y sol, Michelin y Repsol')),
                          trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                          onTap: () => openLegal('fuentes'),
                        ),
                      ],
                    ),
                  ),
                  const _VerifyEmailCard(),
                  FutureBuilder<bool>(
                    future: _isAdmin,
                    builder: (context, s) => s.data == true
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Card(
                              color: AppColors.lavender,
                              child: ListTile(
                                leading: const Icon(Icons.query_stats_rounded,
                                    color: AppColors.aubergine),
                                title: Text(tr('Panel de administración'),
                                    style: TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(tr('Cifras, usuarios, restaurantes, ingresos y datos')),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => const AdminMetricsScreen()),
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 16),
                  Text('DuelsEat v0.2 · ${isProd ? 'producción' : 'pruebas'} · versión $kBuild',
                      textAlign: TextAlign.center, style: t.bodySmall),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}


/// Aviso si el email no está verificado: sin verificarlo, nadie puede encontrarte por él.
class _VerifyEmailCard extends StatefulWidget {
  const _VerifyEmailCard();

  @override
  State<_VerifyEmailCard> createState() => _VerifyEmailCardState();
}

class _VerifyEmailCardState extends State<_VerifyEmailCard> {
  bool _sent = false;

  @override
  Widget build(BuildContext context) {
    final u = AuthService.user;
    if (u == null || u.emailVerified || (u.email ?? '').isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        color: AppColors.peachSoft,
        child: ListTile(
          leading: Icon(Icons.mark_email_unread_outlined, color: AppColors.peachInk),
          title: Text(tr('Verifica tu email'), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(_sent
              ? tr('Te hemos enviado el correo. Ábrelo y vuelve a entrar en la app.')
              : tr('Así tus amigos podrán encontrarte por tu email.')),
          trailing: _sent
              ? null
              : TextButton(
                  onPressed: () async {
                    try {
                      await AuthService.resendVerification();
                      if (mounted) setState(() => _sent = true);
                    } catch (_) {}
                  },
                  child: Text(tr('Enviar')),
                ),
        ),
      ),
    );
  }
}

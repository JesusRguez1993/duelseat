import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../services/auth_service.dart';
import '../utils/legal.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = AuthService.errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _submitEmail() {
    final email = _email.text.trim();
    final pass = _password.text;
    if (email.isEmpty || pass.isEmpty) {
      setState(() => _error = tr('Escribe tu email y tu contraseña.'));
      return;
    }
    if (_register && pass.length < 6) {
      setState(() => _error = tr('La contraseña debe tener al menos 6 caracteres.'));
      return;
    }
    _run(() => _register
        ? AuthService.register(email, pass)
        : AuthService.signInWithEmail(email, pass));
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _error = tr('Escribe tu email y vuelve a pulsar.'));
      return;
    }
    await _run(() => AuthService.resetPassword(email));
    if (mounted && _error == null) {
      showSnack(context, tr('Te hemos enviado un email para cambiar la contraseña.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: AppColors.aubergine,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      color: AppColors.peach,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(Icons.restaurant_menu_rounded,
                        size: 40, color: AppColors.aubergine),
                  ),
                ),
                const SizedBox(height: 18),
                Text(tr('DuelsEat'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.5)),
                const SizedBox(height: 8),
                Text(
                  tr('Apunta restaurantes, valóralos y reta a los tuyos: '
                  '¿quién elige mejor dónde comer?'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: Color(0xCCFFFFFF), height: 1.4),
                ),
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _run(AuthService.signInWithGoogle),
                        icon: const Icon(Icons.account_circle_outlined),
                        label: Text(tr('Continuar con Google')),
                      ),
                      const SizedBox(height: 18),
                      Row(children: [
                        Expanded(child: Divider()),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(tr('o con tu email'),
                              style: TextStyle(color: AppColors.muted, fontSize: 13)),
                        ),
                        Expanded(child: Divider()),
                      ]),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        decoration: InputDecoration(
                            labelText: tr('Email'), prefixIcon: Icon(Icons.mail_outline_rounded)),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.password],
                        onSubmitted: (_) => _submitEmail(),
                        decoration: InputDecoration(
                            labelText: tr('Contraseña'),
                            prefixIcon: Icon(Icons.lock_outline_rounded)),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!, style: TextStyle(color: scheme.error)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.peach,
                          foregroundColor: AppColors.aubergine,
                        ),
                        onPressed: _busy ? null : _submitEmail,
                        child: _busy
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_register ? tr('Crear cuenta') : tr('Entrar')),
                      ),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _register = !_register;
                                  _error = null;
                                }),
                        child: Text(_register
                            ? tr('¿Ya tienes cuenta? Entra')
                            : tr('¿No tienes cuenta? Créala')),
                      ),
                      if (!_register)
                        TextButton(
                          onPressed: _busy ? null : _forgot,
                          child: Text(tr('He olvidado mi contraseña')),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton(
                      onPressed: () => openLegal('privacidad'),
                      style: TextButton.styleFrom(foregroundColor: const Color(0xCCFFFFFF)),
                      child: Text(tr('Privacidad')),
                    ),
                    const Text('·', style: TextStyle(color: Color(0x80FFFFFF))),
                    TextButton(
                      onPressed: () => openLegal('terminos'),
                      style: TextButton.styleFrom(foregroundColor: const Color(0xCCFFFFFF)),
                      child: Text(tr('Condiciones')),
                    ),
                  ],
                ),
                Text(tr('Al entrar aceptas las condiciones y la política de privacidad.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
                const SizedBox(height: 6),
                Text(trf('Versión {0}', [kBuild]),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0x80FFFFFF), fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

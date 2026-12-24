import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import 'home_shell.dart';
import 'login_screen.dart';
import 'profile_edit_screen.dart';
import '../utils/nav.dart';
import '../widgets/brand_splash.dart';
import '../l10n/i18n.dart';

/// Login -> (primera vez) crear perfil -> app.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService.changes,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const BrandSplash();
        }
        final user = snap.data;
        if (user == null) {
          // Cierra perfil, duelos… que quedaran abiertos encima del inicio.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            appNavigator.currentState?.popUntil((r) => r.isFirst);
          });
          return const LoginScreen();
        }
        return _ProfileGate(key: ValueKey(user.uid), uid: user.uid);
      },
    );
  }
}

class _ProfileGate extends StatefulWidget {
  final String uid;
  const _ProfileGate({super.key, required this.uid});

  @override
  State<_ProfileGate> createState() => _ProfileGateState();
}

class _ProfileGateState extends State<_ProfileGate> {
  late final Stream<UserProfile?> _stream = Db.profileStream(widget.uid);
  bool _synced = false;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<UserProfile?>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(trf('No se pudo cargar tu perfil.\n{0}', [snap.error]),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: AuthService.signOut,
                      child: Text(tr('Cerrar sesión')),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const BrandSplash();
        }
        final profile = snap.data;
        if (profile == null) return const ProfileEditScreen(firstTime: true);
        if (!_synced) {
          _synced = true;
          Db.ensureSearchFields(profile).catchError((_) {});
          Db.themeStream().first.then((v) {
            if (v != themeSetting.value) themeSetting.value = v;
          }).catchError((_) {});
        }
        return const HomeShell();
      },
    );
  }
}

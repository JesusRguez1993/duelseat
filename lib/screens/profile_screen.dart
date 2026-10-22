import 'package:flutter/material.dart';

import '../firebase_options.dart';
import '../models/profile.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import 'profile_edit_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final Stream<UserProfile?> _stream = Db.profileStream(Db.uid);
  late final Stream<UserProfile?> _barStream = Db.profileStream(Db.uid);

  Future<void> _deleteAccount() async {
    final ok = await confirmDialog(
      context,
      title: 'Eliminar cuenta',
      message: 'Se borrarán tu perfil y tus restaurantes personales. '
          'Esta acción no se puede deshacer.',
      confirm: 'Eliminar',
      destructive: true,
    );
    if (!ok || !mounted) return;
    String? password;
    if (!AuthService.usesGoogle) {
      password = await textDialog(context,
          title: 'Confirma tu contraseña', label: 'Contraseña', confirm: 'Eliminar', obscure: true);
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
        title: const Text('Mi perfil'),
        actions: [
          StreamBuilder<UserProfile?>(
            stream: _barStream,
            builder: (context, snap) => IconButton(
              tooltip: 'Editar perfil',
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
                          title: const Text('Editar perfil'),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => ProfileEditScreen(initial: p)),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.logout),
                          title: const Text('Cerrar sesión'),
                          onTap: AuthService.signOut,
                        ),
                        ListTile(
                          leading: Icon(Icons.delete_forever_outlined,
                              color: Theme.of(context).colorScheme.error),
                          title: Text('Eliminar cuenta',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                          onTap: _deleteAccount,
                        ),
                      ],
                    ),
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

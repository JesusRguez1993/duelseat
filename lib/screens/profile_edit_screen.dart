import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/profile.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';

class ProfileEditScreen extends StatefulWidget {
  final UserProfile? initial;
  final bool firstTime;

  const ProfileEditScreen({super.key, this.initial, this.firstTime = false});

  @override
  State<ProfileEditScreen> createState() => _ProfileEditScreenState();
}

class _ProfileEditScreenState extends State<ProfileEditScreen> {
  late final TextEditingController _alias;
  late final TextEditingController _bio;
  late final TextEditingController _city;
  String? _photo;
  String? _photoUrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final p = widget.initial;
    final user = AuthService.user;
    _alias = TextEditingController(text: p?.alias ?? user?.displayName ?? '');
    _bio = TextEditingController(text: p?.bio ?? '');
    _city = TextEditingController(text: p?.city ?? '');
    _photo = p?.photo;
    _photoUrl = p?.photoUrl ?? user?.photoURL;
  }

  @override
  void dispose() {
    _alias.dispose();
    _bio.dispose();
    _city.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 320,
        maxHeight: 320,
        imageQuality: 75,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 250000) {
        if (mounted) showSnack(context, 'La imagen es demasiado grande. Prueba con otra.');
        return;
      }
      final mime = x.mimeType ?? 'image/jpeg';
      setState(() => _photo = 'data:$mime;base64,${base64Encode(bytes)}');
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo cargar la imagen.');
    }
  }

  Future<void> _save() async {
    final alias = _alias.text.trim();
    if (alias.isEmpty) {
      showSnack(context, 'Elige un alias.');
      return;
    }
    if (alias.length > 30) {
      showSnack(context, 'El alias puede tener como máximo 30 caracteres.');
      return;
    }
    setState(() => _busy = true);
    try {
      await Db.saveProfile(UserProfile(
        uid: Db.uid,
        alias: alias,
        photo: _photo,
        photoUrl: _photoUrl,
        bio: _bio.text.trim(),
        city: _city.text.trim(),
      ));
      if (!mounted) return;
      if (!widget.firstTime) Navigator.pop(context);
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo guardar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = UserProfile(
      uid: '',
      alias: _alias.text,
      photo: _photo,
      photoUrl: _photoUrl,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.firstTime ? 'Crea tu perfil' : 'Editar perfil'),
        actions: [
          if (widget.firstTime)
            TextButton(onPressed: AuthService.signOut, child: const Text('Salir')),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.firstTime)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    '¡Bienvenido a DuelsEat! Elige cómo te verán tus rivales.',
                    textAlign: TextAlign.center,
                  ),
                ),
              Center(
                child: Stack(
                  children: [
                    ProfileAvatar(profile: preview, name: _alias.text, radius: 56),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: IconButton.filled(
                        onPressed: _pickPhoto,
                        icon: const Icon(Icons.photo_camera_outlined),
                      ),
                    ),
                  ],
                ),
              ),
              if (_photo != null || _photoUrl != null)
                Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _photo = null;
                      _photoUrl = null;
                    }),
                    child: const Text('Quitar foto'),
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _alias,
                maxLength: 30,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Alias *',
                  helperText: 'Es el nombre que verán en los duelos',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _city,
                decoration: const InputDecoration(labelText: 'Ciudad'),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _bio,
                maxLines: 3,
                maxLength: 160,
                decoration: const InputDecoration(
                  labelText: 'Sobre mí',
                  hintText: 'Fan del ramen, enemigo del cilantro…',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _busy ? null : _save,
                child: Text(widget.firstTime ? 'Empezar' : 'Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/profile.dart';
import '../services/auth_service.dart';
import '../services/db.dart';
import '../widgets/avatar.dart';
import '../widgets/common.dart';
import '../l10n/i18n.dart';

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
  late final Set<String> _cuisines = {...?widget.initial?.cuisines};
  late final String _budget = widget.initial?.budget ?? '';
  final Set<String> _diet = {};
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
    Db.getDiet().then((d) {
      if (mounted) setState(() => _diet.addAll(d));
    });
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
      // Cabe en el perfil (las reglas admiten unos 145 KB de imagen).
      if (bytes.length > 145000) {
        if (mounted) showSnack(context, tr('La imagen es demasiado grande. Prueba con otra.'));
        return;
      }
      // Solo los tipos que admiten las reglas (el móvil a veces dice "image/jpg" o nada).
      final raw = (x.mimeType ?? '').toLowerCase();
      final mime = const {'image/png', 'image/webp', 'image/gif'}.contains(raw) ? raw : 'image/jpeg';
      setState(() => _photo = 'data:$mime;base64,${base64Encode(bytes)}');
    } catch (e) {
      if (mounted) showSnack(context, tr('No se pudo cargar la imagen.'));
    }
  }

  Future<void> _save() async {
    final alias = _alias.text.trim();
    if (alias.isEmpty) {
      showSnack(context, tr('Elige un alias.'));
      return;
    }
    final problem = Db.aliasProblem(alias);
    if (problem != null) {
      showSnack(context, problem);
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
        cuisines: kCuisineOptions.where(_cuisines.contains).toList(),
        budget: _budget,
      ));
      try {
        await Db.setDiet(kDietOptions.where(_diet.contains).toList());
      } catch (_) {}
      if (!mounted) return;
      if (!widget.firstTime) Navigator.pop(context);
    } catch (e) {
      if (mounted) showSnack(context, trf('No se pudo guardar: {0}', [e]));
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
        title: Text(widget.firstTime ? tr('Crea tu perfil') : tr('Editar perfil')),
        actions: [
          if (widget.firstTime)
            TextButton(onPressed: AuthService.signOut, child: Text(tr('Salir'))),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.firstTime)
                Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Text(
                    tr('¡Bienvenido a DuelsEat! Elige cómo te verán tus rivales.'),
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
                    child: Text(tr('Quitar foto')),
                  ),
                ),
              const SizedBox(height: 16),
              TextField(
                controller: _alias,
                maxLength: 30,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr('Alias *'),
                  helperText: tr('Es el nombre que verán en los duelos'),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _city,
                decoration: InputDecoration(labelText: tr('Ciudad')),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _bio,
                maxLines: 3,
                maxLength: 160,
                decoration: InputDecoration(
                  labelText: tr('Sobre mí'),
                  hintText: tr('Fan del ramen, enemigo del cilantro…'),
                ),
              ),
              const SizedBox(height: 8),
              Text(tr('¿Sigues alguna dieta o tienes alguna restricción?'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(tr('🔒 Solo lo ves tú. Sirve para que te recomendemos mejor.'),
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in kDietOptions)
                    FilterChip(
                      label: Text(tr(d)),
                      selected: _diet.contains(d),
                      onSelected: (s) => setState(() => s ? _diet.add(d) : _diet.remove(d)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(tr('Tus cocinas favoritas'),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in kCuisineOptions)
                    FilterChip(
                      label: Text(tr(c)),
                      selected: _cuisines.contains(c),
                      onSelected: (s) => setState(() => s ? _cuisines.add(c) : _cuisines.remove(c)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _busy ? null : _save,
                child: Text(widget.firstTime ? tr('Empezar') : tr('Guardar')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../models/profile.dart' show kCuisineOptions;
import '../services/db.dart';
import '../theme.dart';
import 'common.dart';
import '../l10n/i18n.dart';

/// "Sugerir un cambio" en la ficha de un sitio del catálogo: nombre, cocina, dirección,
/// teléfono o web mal, o que ha cerrado. Lo revisa el administrador y, si lo aprueba,
/// sale corregido para todos.
class SuggestEditButton extends StatelessWidget {
  final String placeId;
  final String name;
  final String cuisine;
  final String address;
  final String phone;
  final String website;

  const SuggestEditButton({
    super.key,
    required this.placeId,
    required this.name,
    this.cuisine = '',
    this.address = '',
    this.phone = '',
    this.website = '',
  });

  @override
  Widget build(BuildContext context) {
    if (placeId.isEmpty || placeId.startsWith('mine/')) return const SizedBox.shrink();
    return TextButton.icon(
      onPressed: () => _open(context),
      icon: const Icon(Icons.edit_note_rounded, size: 20),
      label: Text(tr('¿Algún dato mal? Sugerir un cambio')),
    );
  }

  Future<void> _open(BuildContext context) async {
    final n = TextEditingController(text: name);
    final c = TextEditingController(text: cuisine);
    final a = TextEditingController(text: address);
    final p = TextEditingController(text: phone);
    final w = TextEditingController(text: website);
    final note = TextEditingController();
    var closed = false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(ctx).viewInsets.bottom),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(tr('Sugerir un cambio'), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(tr('Corrige lo que esté mal. Lo revisamos y, si encaja, sale corregido para todos.'),
                      style: TextStyle(color: AppColors.muted, fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(controller: n, decoration: InputDecoration(labelText: tr('Nombre'))),
                  const SizedBox(height: 8),
                  TextField(
                    controller: c,
                    decoration: InputDecoration(
                      labelText: tr('Cocina'),
                      suffixIcon: PopupMenuButton<String>(
                        icon: const Icon(Icons.arrow_drop_down_rounded),
                        onSelected: (v) => set(() => c.text = v),
                        itemBuilder: (_) => [for (final x in kCuisineOptions) PopupMenuItem(value: x, child: Text(tr(x)))],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: a, decoration: InputDecoration(labelText: tr('Dirección'))),
                  const SizedBox(height: 8),
                  TextField(controller: p, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr('Teléfono'))),
                  const SizedBox(height: 8),
                  TextField(controller: w, keyboardType: TextInputType.url, decoration: InputDecoration(labelText: tr('Web'))),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: closed,
                    onChanged: (v) => set(() => closed = v == true),
                    title: Text(tr('Ha cerrado definitivamente')),
                  ),
                  TextField(
                    controller: note,
                    maxLength: 300,
                    decoration: InputDecoration(labelText: tr('Algo más (opcional)'), hintText: tr('Horario, se mudó a otra calle…')),
                  ),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Enviar'))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (ok != true) return;
    String? diff(TextEditingController t, String before) =>
        t.text.trim() != before.trim() ? t.text.trim() : null;
    final changes = <String, Object?>{
      if (diff(n, name) case final v?) 'name': v,
      if (diff(c, cuisine) case final v?) 'cuisine': v,
      if (diff(a, address) case final v?) 'address': v,
      if (diff(p, phone) case final v?) 'phone': v,
      if (diff(w, website) case final v?) 'website': v,
      if (closed) 'closed': true,
    };
    if (changes.isEmpty && note.text.trim().isEmpty) {
      if (context.mounted) showSnack(context, tr('No has cambiado nada.'));
      return;
    }
    try {
      await Db.suggestPlaceChange(placeId, name, changes, note.text.trim());
      if (context.mounted) showSnack(context, tr('¡Gracias! Lo revisaremos pronto 🙌'));
    } catch (e) {
      if (context.mounted) {
        showSnack(context, tr('No se pudo enviar. ¿Has verificado tu email? Prueba de nuevo.'));
      }
    }
  }
}

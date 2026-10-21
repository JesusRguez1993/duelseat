import 'package:flutter/material.dart';

import '../models/restaurant.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Formulario de restaurante. Devuelve un [RestaurantDraft] con Navigator.pop.
class RestaurantFormScreen extends StatefulWidget {
  final String title;
  final Restaurant? initial;

  /// Pide la fecha de la visita (duelos y visitados).
  final bool askDate;
  final String submitLabel;

  const RestaurantFormScreen({
    super.key,
    this.title = 'Nuevo restaurante',
    this.initial,
    this.askDate = false,
    this.submitLabel = 'Guardar',
  });

  @override
  State<RestaurantFormScreen> createState() => _RestaurantFormScreenState();
}

class _RestaurantFormScreenState extends State<RestaurantFormScreen> {
  late final TextEditingController _name;
  late final TextEditingController _zone;
  late final TextEditingController _cuisine;
  late final TextEditingController _notes;
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    final r = widget.initial;
    _name = TextEditingController(text: r?.name ?? '');
    _zone = TextEditingController(text: r?.zone ?? '');
    _cuisine = TextEditingController(text: r?.cuisine ?? '');
    _notes = TextEditingController(text: r?.notes ?? '');
    _date = r?.visitedAt ?? DateTime.now();
  }

  @override
  void dispose() {
    _name.dispose();
    _zone.dispose();
    _cuisine.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(now.year - 10),
      lastDate: now,
    );
    if (d != null) setState(() => _date = d);
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      showSnack(context, 'Escribe el nombre del restaurante.');
      return;
    }
    Navigator.pop(
      context,
      RestaurantDraft(
        name: name,
        zone: _zone.text.trim(),
        cuisine: _cuisine.text.trim(),
        notes: _notes.text.trim(),
        visitedAt: widget.askDate ? _date : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: _name,
                autofocus: widget.initial == null,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nombre *'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _zone,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Zona o dirección',
                  hintText: 'Malasaña, Calle Pez 12…',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _cuisine,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Tipo de cocina',
                  hintText: 'Japonés, tapas, brunch…',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Notas',
                  hintText: 'Pedir la tarta de queso, reservar con antelación…',
                ),
              ),
              if (widget.askDate) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.event),
                    title: const Text('Fecha de la visita'),
                    subtitle: Text(fmtDate(_date)),
                    trailing: const Icon(Icons.edit_calendar_outlined),
                    onTap: _pickDate,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14)),
                onPressed: _submit,
                child: Text(widget.submitLabel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/db.dart';
import '../widgets/admin_charts.dart';
import '../widgets/common.dart';

/// Pestañas del panel de administración para lo que llega desde la web pública:
/// - Altas: restaurantes enviados en "¿Abres un restaurante?". Al aprobarlos, el cálculo
///   diario los publica en el buscador (communityPlaces) como "Nuevo".
/// - Prueba: emails apuntados a la prueba, para invitarlos cuando toque.
/// Solo los administradores pueden leer estas colecciones (firestore.rules).

String _when(Object? v) {
  if (v is! Timestamp) return '';
  final d = v.toDate();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
}

class _Filter extends StatelessWidget {
  final List<(String, String)> options;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int> counts;
  const _Filter({required this.options, required this.value, required this.onChanged, required this.counts});

  @override
  Widget build(BuildContext context) {
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final (k, label) in options)
        ChoiceChip(
          label: Text('$label · ${counts[k] ?? 0}'),
          selected: value == k,
          onSelected: (_) => onChanged(k),
        ),
    ]);
  }
}

Widget _wrap(List<Widget> children) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 40), children: children),
      ),
    );

// ------------------------------------------------------------------ Altas

class AdminOpeningsTab extends StatefulWidget {
  const AdminOpeningsTab({super.key});
  @override
  State<AdminOpeningsTab> createState() => _AdminOpeningsTabState();
}

class _AdminOpeningsTabState extends State<AdminOpeningsTab> {
  String _status = 'pending';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      Db.fs.collection('openings').orderBy('at', descending: true).limit(500).snapshots();

  Future<void> _set(DocumentReference ref, String status) async {
    try {
      await ref.update({'status': status, 'reviewedAt': FieldValue.serverTimestamp()});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(status == 'approved'
            ? 'Aprobado. Saldrá en el buscador tras el cálculo diario.'
            : status == 'rejected'
                ? 'Descartado.'
                : 'Vuelve a pendientes.'),
      ));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Sin acceso o error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        String st(Map<String, dynamic> d) => (d['status'] ?? 'pending').toString();
        final counts = <String, int>{};
        for (final d in docs) {
          counts[st(d.data())] = (counts[st(d.data())] ?? 0) + 1;
        }
        final shown = docs.where((d) => st(d.data()) == _status).toList();
        return _wrap([
          PanelCard(
            title: 'Restaurantes enviados desde la web',
            subtitle: 'Formulario "¿Abres un restaurante?" de duelseat.com. Revisa que existe (Google Maps, '
                'Instagram) antes de aprobar: lo aprobado aparece en el buscador al día siguiente.',
            child: _Filter(
              options: const [('pending', 'Pendientes'), ('approved', 'Aprobados'), ('rejected', 'Descartados')],
              value: _status,
              counts: counts,
              onChanged: (v) => setState(() => _status = v),
            ),
          ),
          if (shown.isEmpty)
            const EmptyState(emoji: '🍽️', title: 'Nada por aquí', message: 'Cuando alguien envíe un restaurante aparecerá en esta lista.', inList: true),
          for (final d in shown) _OpeningCard(doc: d, onSet: _set),
        ]);
      },
    );
  }
}

class _OpeningCard extends StatelessWidget {
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  final Future<void> Function(DocumentReference, String) onSet;
  const _OpeningCard({required this.doc, required this.onSet});

  @override
  Widget build(BuildContext context) {
    final d = doc.data();
    final status = (d['status'] ?? 'pending').toString();
    const roles = {'owner': 'Dueño o socio', 'staff': 'Trabaja allí', 'agency': 'Agencia', 'fan': 'Cliente'};
    final lines = [
      [d['address'], d['city']].where((e) => (e ?? '').toString().isNotEmpty).join(', '),
      if ((d['cuisine'] ?? '').toString().isNotEmpty) 'Cocina: ${d['cuisine']}',
      if ((d['opening'] ?? '').toString().isNotEmpty) 'Apertura: ${d['opening']}',
      if ((d['web'] ?? '').toString().isNotEmpty) 'Web: ${d['web']}',
      'Contacto: ${d['email'] ?? ''}${roles[d['role']] != null ? ' · ${roles[d['role']]}' : ''}',
      'Recibido: ${_when(d['at'])}${(d['source'] ?? '').toString().isNotEmpty ? ' · origen: ${d['source']}' : ''}',
    ];
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text((d['name'] ?? '').toString(), style: Theme.of(context).textTheme.titleMedium)),
            StatusPill(status == 'approved' ? 'Aprobado' : status == 'rejected' ? 'Descartado' : 'Pendiente',
                level: status == 'approved' ? 0 : status == 'rejected' ? 2 : 1),
          ]),
          const SizedBox(height: 6),
          for (final l in lines) Padding(padding: const EdgeInsets.only(top: 2), child: SelectableText(l)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (status != 'approved')
              FilledButton.icon(onPressed: () => onSet(doc.reference, 'approved'), icon: const Icon(Icons.check), label: const Text('Aprobar')),
            if (status != 'rejected')
              OutlinedButton.icon(onPressed: () => onSet(doc.reference, 'rejected'), icon: const Icon(Icons.close), label: const Text('Descartar')),
            if (status != 'pending')
              TextButton(onPressed: () => onSet(doc.reference, 'pending'), child: const Text('A pendientes')),
            TextButton.icon(
              onPressed: () => Clipboard.setData(ClipboardData(text: (d['email'] ?? '').toString())),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copiar email'),
            ),
          ]),
        ]),
      ),
    );
  }
}

// ------------------------------------------------------------------ Prueba

class AdminSignupsTab extends StatefulWidget {
  const AdminSignupsTab({super.key});
  @override
  State<AdminSignupsTab> createState() => _AdminSignupsTabState();
}

class _AdminSignupsTabState extends State<AdminSignupsTab> {
  String _status = 'new';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      Db.fs.collection('preregistrations').orderBy('at', descending: true).limit(2000).snapshots();

  Future<void> _set(DocumentReference ref, String status) async {
    try {
      await ref.update({'status': status, if (status == 'invited') 'invitedAt': FieldValue.serverTimestamp()});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Sin acceso o error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        String st(Map<String, dynamic> d) => (d['status'] ?? 'new').toString();
        final counts = <String, int>{};
        final cities = <String, int>{};
        final devices = <String, int>{};
        for (final d in docs) {
          final m = d.data();
          counts[st(m)] = (counts[st(m)] ?? 0) + 1;
          final c = (m['city'] ?? '').toString();
          cities[c.isEmpty ? 'Sin ciudad' : c] = (cities[c.isEmpty ? 'Sin ciudad' : c] ?? 0) + 1;
          final dv = (m['device'] ?? '').toString();
          devices[dv.isEmpty ? 'Sin indicar' : dv] = (devices[dv.isEmpty ? 'Sin indicar' : dv] ?? 0) + 1;
        }
        final shown = docs.where((d) => st(d.data()) == _status).toList();
        String top(Map<String, int> m) {
          final e = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
          return e.take(6).map((x) => '${x.key} ${x.value}').join(' · ');
        }

        return _wrap([
          PanelCard(
            title: 'Apuntados a la prueba · ${docs.length}',
            subtitle: 'Ciudades: ${top(cities)}\nMóvil: ${top(devices)}',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Filter(
                options: const [('new', 'Nuevos'), ('invited', 'Invitados'), ('tester', 'Probando'), ('unsubscribed', 'Baja')],
                value: _status,
                counts: counts,
                onChanged: (v) => setState(() => _status = v),
              ),
              const SizedBox(height: 10),
              if (shown.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: shown.map((d) => d.id).join(', ')));
                    ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('${shown.length} emails copiados (para el correo, en copia oculta).')));
                  },
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text('Copiar los ${shown.length} emails'),
                ),
            ]),
          ),
          if (shown.isEmpty)
            const EmptyState(emoji: '📬', title: 'Nadie en esta lista', message: 'Los preregistros de duelseat.com aparecen aquí.', inList: true),
          for (final d in shown)
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                title: SelectableText(d.id),
                subtitle: Text([
                  (d.data()['city'] ?? '').toString(),
                  (d.data()['device'] ?? '').toString(),
                  _when(d.data()['at']),
                  if ((d.data()['source'] ?? '').toString().isNotEmpty) 'origen: ${d.data()['source']}',
                ].where((e) => e.isNotEmpty).join(' · ')),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) => _set(d.reference, v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'invited', child: Text('Marcar invitado')),
                    PopupMenuItem(value: 'tester', child: Text('Ya está probando')),
                    PopupMenuItem(value: 'unsubscribed', child: Text('Se ha dado de baja')),
                    PopupMenuItem(value: 'new', child: Text('Volver a nuevos')),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

// ------------------------------------------------------------------ Cambios sugeridos

/// Correcciones de fichas que envía la gente ("Sugerir un cambio"). Al aprobar, la
/// corrección se guarda en placeFixes y la app la muestra a todos al abrir la ficha.
class AdminSuggestionsTab extends StatefulWidget {
  const AdminSuggestionsTab({super.key});
  @override
  State<AdminSuggestionsTab> createState() => _AdminSuggestionsTabState();
}

class _AdminSuggestionsTabState extends State<AdminSuggestionsTab> {
  String _status = 'pending';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      Db.fs.collection('placeSuggestions').orderBy('at', descending: true).limit(300).snapshots();

  static const _labels = {
    'name': 'Nombre', 'cuisine': 'Cocina', 'address': 'Dirección', 'phone': 'Teléfono', 'website': 'Web', 'closed': 'Ha cerrado',
  };

  Future<void> _act(QueryDocumentSnapshot<Map<String, dynamic>> d, String status) async {
    try {
      if (status == 'approved') {
        await Db.approvePlaceChange(d.reference, d.data());
      } else {
        await d.reference.update({'status': status, 'reviewedAt': FieldValue.serverTimestamp()});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(status == 'approved' ? 'Aprobado: ya sale corregido en la ficha.' : 'Hecho.')));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Sin acceso o error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        String st(Map<String, dynamic> d) => (d['status'] ?? 'pending').toString();
        final counts = <String, int>{};
        for (final d in docs) {
          counts[st(d.data())] = (counts[st(d.data())] ?? 0) + 1;
        }
        final shown = docs.where((d) => st(d.data()) == _status).toList();
        return _wrap([
          PanelCard(
            title: 'Cambios sugeridos en fichas',
            subtitle: 'Lo que la gente corrige con "Sugerir un cambio". Compruébalo (Google Maps, su web) antes de aprobar.',
            child: _Filter(
              options: const [('pending', 'Pendientes'), ('approved', 'Aprobados'), ('rejected', 'Descartados')],
              value: _status,
              counts: counts,
              onChanged: (v) => setState(() => _status = v),
            ),
          ),
          if (shown.isEmpty)
            const EmptyState(emoji: '✏️', title: 'Nada por aquí', message: 'Cuando alguien sugiera un cambio aparecerá aquí.', inList: true),
          for (final d in shown)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text((d.data()['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('${d.data()['placeId']} · ${_when(d.data()['at'])}', style: const TextStyle(fontSize: 12)),
                    const SizedBox(height: 6),
                    for (final e in Map<String, dynamic>.from((d.data()['changes'] as Map?) ?? const {}).entries)
                      Text('• ${_labels[e.key] ?? e.key}: ${e.value == true ? 'sí' : e.value}'),
                    if ((d.data()['note'] ?? '').toString().isNotEmpty) Text('“${d.data()['note']}”', style: const TextStyle(fontStyle: FontStyle.italic)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [
                      if (_status != 'approved')
                        FilledButton.icon(onPressed: () => _act(d, 'approved'), icon: const Icon(Icons.check_rounded), label: const Text('Aprobar')),
                      if (_status != 'rejected')
                        OutlinedButton.icon(onPressed: () => _act(d, 'rejected'), icon: const Icon(Icons.close_rounded), label: const Text('Descartar')),
                      if (_status != 'pending')
                        TextButton(onPressed: () => _act(d, 'pending'), child: const Text('Volver a pendientes')),
                    ]),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Denuncias de usuarios ("Bloquear o denunciar").
class AdminReportsTab extends StatefulWidget {
  const AdminReportsTab({super.key});
  @override
  State<AdminReportsTab> createState() => _AdminReportsTabState();
}

class _AdminReportsTabState extends State<AdminReportsTab> {
  String _status = 'pending';
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _stream =
      Db.fs.collection('reports').orderBy('at', descending: true).limit(300).snapshots();

  static const _reasons = {
    'spam': 'Spam o publicidad',
    'offensive': 'Ofensivo o acoso',
    'impersonation': 'Suplantación',
    'other': 'Otro motivo',
  };

  Future<void> _act(QueryDocumentSnapshot<Map<String, dynamic>> d, String status) async {
    try {
      await d.reference.update({'status': status, 'reviewedAt': FieldValue.serverTimestamp()});
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text('Sin acceso o error: ${snap.error}'));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snap.data!.docs;
        String st(Map<String, dynamic> d) => (d['status'] ?? 'pending').toString();
        final counts = <String, int>{};
        for (final d in docs) {
          counts[st(d.data())] = (counts[st(d.data())] ?? 0) + 1;
        }
        final shown = docs.where((d) => st(d.data()) == _status).toList();
        return _wrap([
          PanelCard(
            title: 'Denuncias de usuarios',
            subtitle: 'Lo que la gente envía con "Bloquear o denunciar". Revisa el perfil denunciado y, si hace falta, escribe a la persona o borra su cuenta desde Firebase.',
            child: _Filter(
              options: const [('pending', 'Pendientes'), ('reviewed', 'Revisadas'), ('dismissed', 'Descartadas')],
              value: _status,
              counts: counts,
              onChanged: (v) => setState(() => _status = v),
            ),
          ),
          if (shown.isEmpty)
            const EmptyState(emoji: '🛡️', title: 'Nada por aquí', message: 'Cuando alguien denuncie a otro usuario aparecerá aquí.', inList: true),
          for (final d in shown)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FutureBuilder(
                      future: Db.getProfile((d.data()['target'] ?? '').toString()),
                      builder: (context, p) => Text(
                        'Denunciado: ${p.data?.alias ?? '(sin perfil)'}',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      ),
                    ),
                    Text('${_reasons[d.data()['reason']] ?? d.data()['reason']} · ${_when(d.data()['at'])}', style: const TextStyle(fontSize: 12)),
                    SelectableText('Usuario: ${d.data()['target']} · Denuncia de: ${d.data()['uid']}', style: const TextStyle(fontSize: 11)),
                    if ((d.data()['note'] ?? '').toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('“${d.data()['note']}”', style: const TextStyle(fontStyle: FontStyle.italic)),
                      ),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [
                      if (_status != 'reviewed')
                        FilledButton.icon(onPressed: () => _act(d, 'reviewed'), icon: const Icon(Icons.check_rounded), label: const Text('Revisada')),
                      if (_status != 'dismissed')
                        OutlinedButton.icon(onPressed: () => _act(d, 'dismissed'), icon: const Icon(Icons.close_rounded), label: const Text('Descartar')),
                      if (_status != 'pending')
                        TextButton(onPressed: () => _act(d, 'pending'), child: const Text('Volver a pendientes')),
                    ]),
                  ],
                ),
              ),
            ),
        ]);
      },
    );
  }
}

/// Enlaces de socios (afiliados): se editan aquí y la app los usa al momento (affiliates/config).
class AdminPartnersTab extends StatefulWidget {
  const AdminPartnersTab({super.key});
  @override
  State<AdminPartnersTab> createState() => _AdminPartnersTabState();
}

class _AdminPartnersTabState extends State<AdminPartnersTab> {
  static const _sections = [
    ('delivery', 'Pedir a domicilio (ficha)', ['name', 'url'],
        'url admite {q} (nombre del sitio) y {city} (ciudad). Vacío = Uber Eats y Just Eat sin código.'),
    ('plans', 'Planes con amigos (Explorar)', ['title', 'subtitle', 'url', 'city'],
        'city vacía = en todas las ciudades. Se ven hasta 4.'),
    ('prizes', 'Premio de verdad (crear duelo)', ['title', 'subtitle', 'url'], 'Se ven hasta 3.'),
  ];
  static const _labels = {'name': 'Nombre', 'title': 'Título', 'subtitle': 'Detalle', 'url': 'Enlace', 'city': 'Ciudad'};

  final _data = <String, List<Map<String, TextEditingController>>>{};
  bool _loaded = false, _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    Map<String, dynamic> d = const {};
    try {
      d = (await Db.fs.collection('affiliates').doc('config').get()).data() ?? const {};
    } catch (_) {}
    for (final (key, _, fields, _) in _sections) {
      _data[key] = [
        for (final e in (d[key] as List? ?? const []))
          if (e is Map) {for (final f in fields) f: TextEditingController(text: (e[f] ?? '').toString())},
      ];
    }
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Db.fs.collection('affiliates').doc('config').set({
        for (final (key, _, _, _) in _sections)
          key: [
            for (final row in _data[key]!)
              if ((row['url']?.text ?? '').trim().isNotEmpty) {for (final e in row.entries) e.key: e.value.text.trim()},
          ],
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guardado: ya se ve en la app.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    return _wrap([
      PanelCard(
        title: 'Enlaces de socios',
        subtitle: 'Pega aquí los enlaces con tu código de afiliado. Las filas sin enlace no se guardan.',
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.save_rounded),
            label: const Text('Guardar'),
          ),
        ),
      ),
      for (final (key, title, fields, help) in _sections)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                Text(help, style: const TextStyle(fontSize: 12)),
                for (final (i, row) in _data[key]!.indexed)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(children: [
                            for (final f in fields)
                              TextField(
                                controller: row[f],
                                decoration: InputDecoration(labelText: _labels[f], isDense: true),
                              ),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Quitar',
                          onPressed: () => setState(() => _data[key]!.removeAt(i)),
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => setState(() => _data[key]!.add({for (final f in fields) f: TextEditingController()})),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Añadir'),
                ),
              ],
            ),
          ),
        ),
    ]);
  }
}

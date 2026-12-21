import 'package:flutter/material.dart';

import '../services/db.dart';
import 'common.dart';

/// Aviso de cierre de un sitio y botón "¿Ha cerrado?".
/// Reglas: un aviso por persona; con 2 personas distintas se muestra "Puede que haya cerrado";
/// con 3 o más se marca como cerrado y deja de recomendarse. Si alguien registra una visita
/// después, se anula.
class ClosureInfo extends StatefulWidget {
  final String placeId;
  final String name;
  const ClosureInfo({super.key, required this.placeId, required this.name});

  @override
  State<ClosureInfo> createState() => _ClosureInfoState();
}

class _ClosureInfoState extends State<ClosureInfo> {
  String? _status;
  bool _mine = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    if (widget.placeId.isEmpty) return;
    Future.wait([Db.placeStatus(widget.placeId), Db.hasReportedClosed(widget.placeId)]).then((r) {
      if (mounted) {
        setState(() {
          _status = r[0] as String?;
          _mine = r[1] as bool;
          _loaded = true;
        });
      }
    });
  }

  Future<void> _report() async {
    if (_mine) {
      await Db.undoReportClosed(widget.placeId);
      if (mounted) setState(() => _mine = false);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '¿${widget.name} ha cerrado?',
      message: 'Cuando 3 personas distintas avisen, lo marcaremos como cerrado. '
          'Si alguien registra una visita después, se anula.',
      confirm: 'Sí, ha cerrado',
    );
    if (!ok) return;
    try {
      await Db.reportClosed(widget.placeId, widget.name);
      if (mounted) {
        setState(() => _mine = true);
        showSnack(context, 'Gracias por avisar.');
      }
    } catch (e) {
      if (mounted) showSnack(context, 'No se pudo guardar el aviso: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.placeId.isEmpty || !_loaded) return const SizedBox.shrink();
    final outline = Theme.of(context).colorScheme.outline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_status != null)
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(_status == 'closed' ? 'Cerrado según la comunidad' : 'Puede que haya cerrado'),
              subtitle: const Text('Varias personas han avisado de que ya no está abierto.'),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _report,
            icon: Icon(_mine ? Icons.undo_rounded : Icons.store_mall_directory_outlined, size: 18),
            label: Text(_mine ? 'Ya avisaste de que ha cerrado (deshacer)' : '¿Ha cerrado? Avisar',
                style: TextStyle(color: outline)),
          ),
        ),
      ],
    );
  }
}

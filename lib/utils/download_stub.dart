import 'dart:typed_data';

/// Fuera de la web no hay descarga directa.
Future<bool> downloadBytes(Uint8List bytes, String filename, String mime) async => false;

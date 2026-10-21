/// Media de los valores no nulos. Devuelve null si no hay ninguno.
double? averageOf(Iterable<double?> values) {
  var sum = 0.0;
  var n = 0;
  for (final v in values) {
    if (v != null) {
      sum += v;
      n++;
    }
  }
  return n == 0 ? null : sum / n;
}

/// Convierte el mapa de notas de Firestore (num o null) a `Map<String, double?>`.
Map<String, double?> parseScores(Object? raw) {
  final out = <String, double?>{};
  if (raw is Map) {
    raw.forEach((k, v) {
      out[k.toString()] = v is num ? v.toDouble() : null;
    });
  }
  return out;
}

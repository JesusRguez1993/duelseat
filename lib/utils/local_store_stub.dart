final Map<String, String> _mem = {};

/// Guardado local pequeño (en móvil nativo, solo en memoria por ahora).
String? localGet(String key) => _mem[key];
void localSet(String key, String value) => _mem[key] = value;

final Stopwatch _clock = Stopwatch()..start();

/// Milisegundos desde que arrancó la app.
double pageMillis() => _clock.elapsedMilliseconds.toDouble();

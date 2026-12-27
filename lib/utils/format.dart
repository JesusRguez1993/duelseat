import '../l10n/i18n.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String fmtDate(DateTime? d) =>
    d == null ? '' : '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// 4.5 -> "4,5"; null -> "—".
String fmtScore(double? v) =>
    v == null ? '—' : v.toStringAsFixed(1).replaceAll('.', I18n.lang == 'en' ? '.' : ',');

String fmtTimeLeft(DateTime end) {
  final d = end.difference(DateTime.now());
  if (d.isNegative) return tr('fecha cumplida · esperando notas');
  if (d.inDays >= 2) return trf('quedan {0} días', [d.inDays]);
  if (d.inDays == 1) return tr('queda 1 día');
  if (d.inHours >= 1) return trf('quedan {0} h', [d.inHours]);
  return trf('quedan {0} min', [d.inMinutes]);
}

String joinNames(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} ${tr('y')} ${names.last}';
}

/// Prefijo telefónico de cada país del catálogo.
const _phonePrefixes = {
  'ES': '+34', 'PT': '+351', 'FR': '+33', 'DE': '+49', 'GB': '+44', 'IT': '+39', 'US': '+1',
};

String phonePrefix(String country) => _phonePrefixes[country] ?? '+34';

/// "612 34 56 78" -> "+34 612 34 56 78". Si ya lleva prefijo (o 00), se deja igual.
String withPrefix(String phone, String country) {
  final p = phone.trim();
  if (p.isEmpty || p.startsWith('+')) return p;
  if (p.startsWith('00')) return '+${p.substring(2)}';
  return '${phonePrefix(country)} $p';
}

/// Tiempo desde una fecha, corto: "3 meses", "1 año", "5 días".
String fmtSince(DateTime d) {
  final days = DateTime.now().difference(d).inDays;
  if (days < 1) return tr('hoy');
  if (days < 31) return days == 1 ? tr('1 día') : trf('{0} días', [days]);
  final months = (days / 30.4).floor();
  if (months < 12) return months == 1 ? tr('1 mes') : trf('{0} meses', [months]);
  final years = (days / 365).floor();
  return years == 1 ? tr('1 año') : trf('{0} años', [years]);
}

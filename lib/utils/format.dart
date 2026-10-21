String _two(int n) => n.toString().padLeft(2, '0');

String fmtDate(DateTime? d) =>
    d == null ? '' : '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// 4.5 -> "4,5"; null -> "—".
String fmtScore(double? v) =>
    v == null ? '—' : v.toStringAsFixed(1).replaceAll('.', ',');

String fmtTimeLeft(DateTime end) {
  final d = end.difference(DateTime.now());
  if (d.isNegative) return 'terminado';
  if (d.inDays >= 2) return 'quedan ${d.inDays} días';
  if (d.inDays == 1) return 'queda 1 día';
  if (d.inHours >= 1) return 'quedan ${d.inHours} h';
  return 'quedan ${d.inMinutes} min';
}

String joinNames(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
}

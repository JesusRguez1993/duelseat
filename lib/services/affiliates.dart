import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/i18n.dart';
import '../models/restaurant.dart';
import '../theme.dart';
import 'db.dart';
import 'metrics.dart';

/// Enlaces de socios (afiliados): pedir a domicilio, planes con amigos y premios para duelos.
///
/// Se configuran sin desplegar en Firestore, documento `affiliates/config`:
/// - `delivery`: [{name, url}] — url con {q} (nombre del sitio) y {city} (ciudad, en minúsculas y con guiones).
/// - `plans`: [{title, subtitle, url, city}] — planes en una ciudad (city vacía = en todas).
/// - `prizes`: [{title, subtitle, url}] — premios de verdad para un duelo.
/// Si no hay `delivery` configurado se usan Uber Eats y Just Eat sin código de afiliado;
/// `plans` y `prizes` no se muestran hasta que haya alguno.
class Affiliates {
  static Map<String, dynamic>? _cfg;
  static Future<void>? _loading;

  static Future<void> load() => _loading ??= () async {
        try {
          _cfg = (await Db.fs.collection('affiliates').doc('config').get()).data() ?? const {};
        } catch (_) {
          _cfg = const {};
        }
      }();

  static List<Map<String, String>> _list(String key) => [
        for (final e in (_cfg?[key] as List? ?? const []))
          if (e is Map) {for (final k in e.keys) k.toString(): (e[k] ?? '').toString()},
      ];

  // Solo servicios con programa de afiliados (Uber Eats y Just Eat). Sin código todavía:
  // cuando haya, se pone la url con el código en affiliates/config.delivery.
  static const _defaultDelivery = [
    {'name': 'Uber Eats', 'url': 'https://www.ubereats.com/es/search?q={q}'},
    {'name': 'Just Eat', 'url': 'https://www.just-eat.es/'},
  ];

  static List<Map<String, String>> get delivery {
    final l = _list('delivery');
    return l.isEmpty ? _defaultDelivery : l;
  }

  static List<Map<String, String>> plansFor(String city) {
    final c = slug(city);
    return _list('plans').where((p) => (p['city'] ?? '').isEmpty || slug(p['city']!) == c).take(4).toList();
  }

  static List<Map<String, String>> get prizes => _list('prizes').take(3).toList();

  static String slug(String s) {
    const from = 'áàäâéèëêíìïîóòöôúùüûñç';
    const to = 'aaaaeeeeiiiioooouuuunc';
    final b = StringBuffer();
    for (final ch in s.toLowerCase().trim().split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
  }

  static Future<void> open(String url, String kind, String name) async {
    Metrics.log(Ev.contactClick, {'kind': 'partner_$kind', 'partner': name});
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
}

/// "¿Hoy en casa?" al final de la ficha: pedir el sitio a domicilio.
class DeliveryLinks extends StatelessWidget {
  final Restaurant r;
  const DeliveryLinks(this.r, {super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Affiliates.load(),
      builder: (context, _) {
        final links = Affiliates.delivery;
        final city = Affiliates.slug(r.zone);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.moped_outlined, size: 18, color: AppColors.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('¿Hoy en casa?'), style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    Wrap(
                      spacing: 14,
                      children: [
                        for (final l in links)
                          InkWell(
                            onTap: () => Affiliates.open(
                              (l['url'] ?? '')
                                  .replaceAll('{q}', Uri.encodeComponent(r.name))
                                  .replaceAll('{city}', city),
                              'delivery',
                              l['name'] ?? '',
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(trf('Pedir por {0}', [l['name'] ?? '']),
                                  style: TextStyle(
                                      fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.aubergineSoft)),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bloque de enlaces patrocinados (planes o premios); no aparece si no hay ninguno.
class PartnerBlock extends StatelessWidget {
  final String title;
  final String note;
  final String kind;
  final List<Map<String, String>> Function() items;
  const PartnerBlock({super.key, required this.title, required this.note, required this.kind, required this.items});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: Affiliates.load(),
      builder: (context, _) {
        final list = items();
        if (list.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(top: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final p in list)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Affiliates.open(p['url'] ?? '', kind, p['title'] ?? ''),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p['title'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                              if ((p['subtitle'] ?? '').isNotEmpty)
                                Text(p['subtitle']!, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                            ],
                          ),
                        ),
                        Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.muted),
                      ],
                    ),
                  ),
                ),
              Text(note, style: TextStyle(fontSize: 11, color: AppColors.muted)),
            ],
          ),
        );
      },
    );
  }
}

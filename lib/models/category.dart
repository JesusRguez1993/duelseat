import '../l10n/i18n.dart';

/// Apartado que se puntúa de 0 a 5 estrellas (o "No aplica").
class RatingCategory {
  final String id;
  final String name;
  final String? hint;

  const RatingCategory(this.id, this.name, [this.hint]);

  /// Para mostrar: traducido si es un apartado de los de serie (el guardado sigue en español).
  String get label => tr(name);
  String? get hintLabel => hint == null ? null : tr(hint!);

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        if (hint != null) 'hint': hint,
      };

  factory RatingCategory.fromMap(Map<String, dynamic> m) => RatingCategory(
        (m['id'] ?? '').toString(),
        (m['name'] ?? '').toString(),
        m['hint'] as String?,
      );
}

const List<RatingCategory> defaultCategories = [
  RatingCategory('comida', 'Comida'),
  RatingCategory('bebida', 'Bebida'),
  RatingCategory('precio', 'Precio', 'Más estrellas = más barato'),
  RatingCategory('calidad_precio', 'Calidad-precio'),
  RatingCategory('atencion', 'Atención'),
  RatingCategory('ambiente', 'Ambiente'),
  RatingCategory('recomendaciones', 'Recomendaciones', 'Lo que os recomendaron'),
  RatingCategory('postres', 'Postres'),
  RatingCategory('espera', 'Tiempo de espera', 'Más estrellas = menos espera'),
  RatingCategory('bano', 'Baño', 'Limpieza y estado del baño'),
  RatingCategory('reserva', 'Facilidad para reservar'),
];

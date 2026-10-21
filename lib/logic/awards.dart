import '../models/category.dart';

class Award {
  final String emoji;
  final String title;
  final String reason;
  const Award(this.emoji, this.title, this.reason);
}

/// Premio de broma para quien gana cada apartado.
Award awardFor(RatingCategory c) {
  switch (c.id) {
    case 'precio':
      return const Award('🪙', 'El más agarrado', 'Propuso los sitios más baratos');
    case 'calidad_precio':
      return const Award('📈', 'El Lobo de Wall Street', 'Mejor calidad-precio');
    case 'comida':
      return const Award('👨‍🍳', 'MasterChef', 'La mejor comida');
    case 'bebida':
      return const Award('🍷', 'Sumiller de barra', 'Lo mejor para beber');
    case 'atencion':
      return const Award('🤵', 'Trato VIP', 'Donde mejor os atendieron');
    case 'ambiente':
      return const Award('🕯️', 'Interiorista', 'El mejor ambiente');
    case 'recomendaciones':
      return const Award('🔮', 'El Oráculo', 'Las mejores recomendaciones');
    case 'postres':
      return const Award('🍰', 'Goloso oficial', 'Los mejores postres');
    case 'espera':
      return const Award('⚡', 'Speedy González', 'Donde menos esperasteis');
    default:
      return Award('🏅', 'Campeón de ${c.name}', 'Mejor nota en ${c.name}');
  }
}

const generousAward =
    Award('😇', 'Corazón de oro', 'Quien puso las notas más generosas');
const harshAward =
    Award('🧐', 'Crítico implacable', 'Quien puso las notas más duras');

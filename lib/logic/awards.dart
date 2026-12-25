import '../models/category.dart';
import '../l10n/i18n.dart';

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
      return Award('🪙', tr('El más agarrado'), tr('Propuso los sitios más baratos'));
    case 'calidad_precio':
      return Award('📈', tr('El Lobo de Wall Street'), tr('Mejor calidad-precio'));
    case 'comida':
      return Award('👨‍🍳', tr('MasterChef'), tr('La mejor comida'));
    case 'bebida':
      return Award('🍷', tr('Sumiller de barra'), tr('Lo mejor para beber'));
    case 'atencion':
      return Award('🤵', tr('Trato VIP'), tr('Donde mejor os atendieron'));
    case 'ambiente':
      return Award('🕯️', tr('Interiorista'), tr('El mejor ambiente'));
    case 'recomendaciones':
      return Award('🔮', tr('El Oráculo'), tr('Las mejores recomendaciones'));
    case 'postres':
      return Award('🍰', tr('Goloso oficial'), tr('Los mejores postres'));
    case 'espera':
      return Award('⚡', tr('Speedy González'), tr('Donde menos esperasteis'));
    default:
      return Award('🏅', trf('Campeón de {0}', [c.label]), trf('Mejor nota en {0}', [c.label]));
  }
}

Award get generousAward =>
    Award('😇', tr('Corazón de oro'), tr('Quien puso las notas más generosas'));
Award get harshAward =>
    Award('🧐', tr('Crítico implacable'), tr('Quien puso las notas más duras'));

import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

class UserProfile {
  final String uid;
  final String alias;

  /// Foto subida por el usuario, comprimida, como data URL (data:image/jpeg;base64,...).
  final String? photo;

  /// Foto de la cuenta de Google, si la hay.
  final String? photoUrl;
  final String bio;
  final String city;

  /// Tipos de comida favoritos.
  final List<String> cuisines;

  /// Presupuesto habitual: '€', '€€', '€€€' o '€€€€' ('' sin indicar).
  final String budget;

  UserProfile({
    required this.uid,
    required this.alias,
    this.photo,
    this.photoUrl,
    this.bio = '',
    this.city = '',
    this.cuisines = const [],
    this.budget = '',
  });

  late final Uint8List? photoBytes = _decode(photo);

  static Uint8List? _decode(String? dataUrl) {
    if (dataUrl == null || !dataUrl.contains(',')) return null;
    try {
      return base64Decode(dataUrl.substring(dataUrl.indexOf(',') + 1));
    } catch (_) {
      return null;
    }
  }

  factory UserProfile.fromDoc(DocumentSnapshot<Map<String, dynamic>> d) {
    final m = d.data() ?? const <String, dynamic>{};
    return UserProfile(
      uid: d.id,
      alias: (m['alias'] ?? '').toString(),
      photo: m['photo'] as String?,
      photoUrl: m['photoUrl'] as String?,
      bio: (m['bio'] ?? '').toString(),
      city: (m['city'] ?? '').toString(),
      cuisines: List<String>.from((m['cuisines'] as List?) ?? const []),
      budget: (m['budget'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() => {
        'alias': alias,
        'photo': photo,
        'photoUrl': photoUrl,
        'bio': bio,
        'city': city,
        'cuisines': cuisines,
        'budget': budget,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

/// Opciones de cocina para el perfil.
const List<String> kCuisineOptions = [
  'Española', 'Tapas', 'Mediterránea', 'Italiana', 'Pizza', 'Japonesa', 'Sushi',
  'Ramen', 'China', 'Coreana', 'Tailandesa', 'India', 'Mexicana', 'Peruana',
  'Argentina', 'Hamburguesas', 'Carnes', 'Marisco', 'Libanesa', 'Griega',
  'Vegetariana', 'Vegana', 'Brunch', 'Postres',
];

const List<String> kBudgetOptions = ['€', '€€', '€€€', '€€€€'];

/// Dieta o restricciones. Es información delicada (puede decir algo de tu salud), así
/// que no va en el perfil público: se guarda en tus ajustes privados y solo la ves tú.
const List<String> kDietOptions = [
  'Vegetariana', 'Vegana', 'Sin gluten', 'Sin lactosa', 'Sin marisco', 'Sin frutos secos', 'Halal', 'Kosher',
];

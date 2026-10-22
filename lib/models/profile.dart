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

  UserProfile({
    required this.uid,
    required this.alias,
    this.photo,
    this.photoUrl,
    this.bio = '',
    this.city = '',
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
    );
  }

  Map<String, dynamic> toMap() => {
        'alias': alias,
        'aliasLower': alias.trim().toLowerCase(),
        'photo': photo,
        'photoUrl': photoUrl,
        'bio': bio,
        'city': city,
        'updatedAt': FieldValue.serverTimestamp(),
      };
}

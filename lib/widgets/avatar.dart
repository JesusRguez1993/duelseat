import 'package:flutter/material.dart';

import '../models/profile.dart';
import '../services/db.dart';

class ProfileAvatar extends StatelessWidget {
  final UserProfile? profile;
  final String name;
  final double radius;

  const ProfileAvatar({
    super.key,
    required this.profile,
    required this.name,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ImageProvider? image;
    final bytes = profile?.photoBytes;
    if (bytes != null) {
      image = MemoryImage(bytes);
    } else if ((profile?.photoUrl ?? '').isNotEmpty) {
      image = NetworkImage(profile!.photoUrl!);
    }
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      backgroundImage: image,
      child: image == null
          ? Text(initial,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: radius * 0.9))
          : null,
    );
  }
}

/// Avatar de cualquier usuario a partir de su uid.
class UserAvatar extends StatelessWidget {
  final String uid;
  final String name;
  final double radius;

  const UserAvatar({super.key, required this.uid, required this.name, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<UserProfile?>(
      future: ProfileCache.get(uid),
      builder: (context, snap) =>
          ProfileAvatar(profile: snap.data, name: name, radius: radius),
    );
  }
}

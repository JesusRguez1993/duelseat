import 'package:geolocator/geolocator.dart';

class LatLng {
  final double lat;
  final double lng;
  const LatLng(this.lat, this.lng);
}

/// Ubicación del dispositivo, con caché en memoria.
class LocationService {
  LocationService._();

  static LatLng? last;

  /// true si ya tenemos permiso (no muestra ninguna petición).
  static Future<bool> hasPermission() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Pide permiso si hace falta y devuelve la posición (o null).
  static Future<LatLng?> current({bool ask = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return last;
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied && ask) {
        p = await Geolocator.requestPermission();
      }
      if (p != LocationPermission.always && p != LocationPermission.whileInUse) {
        return last;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 12),
        ),
      );
      last = LatLng(pos.latitude, pos.longitude);
      return last;
    } catch (_) {
      return last;
    }
  }
}

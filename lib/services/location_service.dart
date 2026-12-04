import 'package:geolocator/geolocator.dart';

/// A best-effort GPS fix for a check-in/check-out action, or 'unavailable' when one
/// couldn't be captured. `status` matches the backend's locationStatus enum ('ok' / 'unavailable').
class LocationResult {
  final double? lat;
  final double? lng;
  final int? accuracyM;
  final String status;

  const LocationResult({this.lat, this.lng, this.accuracyM, required this.status});

  const LocationResult.unavailable()
      : lat = null,
        lng = null,
        accuracyM = null,
        status = 'unavailable';

  Map<String, dynamic> toJson() => {
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (accuracyM != null) 'accuracyM': accuracyM,
        'locationStatus': status,
      };
}

class LocationService {
  /// Design decision: GPS never blocks a check-in/check-out (no distance check, no
  /// geofence). Every failure mode here - service disabled, permission denied or
  /// permanently denied, timeout, or any other error - falls back to 'unavailable'
  /// instead of throwing, so the visit action itself always goes through.
  ///
  /// The outer `.timeout(...)` covers the permission prompt itself, not just the
  /// position fetch: `checkPermission()`/`requestPermission()` have no timeout of their
  /// own, so a prompt the rep never answers (ignored, backgrounded, or - as seen when
  /// driving this through an automated CDP session with no human to click Allow/Block -
  /// never shown at all) would otherwise hang the whole check-in/check-out indefinitely.
  Future<LocationResult> getCurrentPosition() {
    return _getCurrentPosition().timeout(
      const Duration(seconds: 20),
      onTimeout: () => const LocationResult.unavailable(),
    );
  }

  Future<LocationResult> _getCurrentPosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return const LocationResult.unavailable();

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return const LocationResult.unavailable();
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );

      return LocationResult(
        lat: position.latitude,
        lng: position.longitude,
        accuracyM: position.accuracy.round(),
        status: 'ok',
      );
    } catch (_) {
      return const LocationResult.unavailable();
    }
  }
}

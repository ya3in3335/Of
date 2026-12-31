import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';

class GeocodingResult {
  const GeocodingResult({
    required this.label,
    required this.point,
    this.commune,
    this.wilaya,
    this.name,
    this.address,
    this.kind,
    this.fromPlaces = false,
  });

  final String label;
  final LatLng point;
  final String? commune;
  final String? wilaya;

  /// The shop's own name, when the result came from Google Places. A customer
  /// who listed their shop is found by that name, which is what people type.
  final String? name;

  /// The street line, without the name.
  final String? address;

  /// "Quincaillerie", "Restaurant"… shown under the name to tell two shops apart.
  final String? kind;

  final bool fromPlaces;
}

/// Place and address search. Only the text typed by the user is sent; no
/// customer identity leaves the app.
///
/// Google Places first, through the `places` Edge Function, because the shops
/// this directory is full of are listed there under their own name and are
/// almost never in OpenStreetMap. Nominatim stays as the fallback, so search
/// keeps working before the Google key is set and if the function is down.
class GeocodingService {
  GeocodingService({http.Client? client, this.supabase}) : _client = client ?? http.Client();

  final http.Client _client;

  /// null in tests and before sign-in; search then uses OpenStreetMap only.
  final SupabaseClient? supabase;

  Future<List<GeocodingResult>> search(String query, {String language = 'fr', LatLng? near}) async {
    final text = query.trim();
    if (text.length < 3) return const [];
    final places = await _searchPlaces(text, language: language, near: near);
    if (places != null && places.isNotEmpty) return places;
    return _searchNominatim(text, language: language);
  }

  /// null when Places is unavailable (no key, no session, any error), which
  /// tells [search] to fall back rather than show the user an error.
  Future<List<GeocodingResult>?> _searchPlaces(String text, {required String language, LatLng? near}) async {
    final supabase = this.supabase;
    if (supabase == null || supabase.auth.currentSession == null) return null;
    try {
      final response = await supabase.functions.invoke(
        'places',
        body: {
          'q': text,
          'lang': language,
          if (near != null) 'lat': near.latitude,
          if (near != null) 'lng': near.longitude,
        },
      );
      final data = response.data;
      if (data is! Map) return null;
      if (data['configured'] != true) return null;
      final raw = (data['results'] as List?) ?? const [];
      return raw.cast<Map<String, dynamic>>().map((m) {
        final name = m['name'] as String?;
        final address = m['address'] as String?;
        return GeocodingResult(
          label: [name, address].where((s) => s != null && s.trim().isNotEmpty).join(' — '),
          point: LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble()),
          commune: m['commune'] as String?,
          wilaya: m['wilaya'] as String?,
          name: name,
          address: address,
          kind: m['kind'] as String?,
          fromPlaces: true,
        );
      }).toList();
    } on Exception {
      return null;
    }
  }

  /// The address at a point, for filling the wilaya and the commune after a
  /// place is shared in from Google Maps. OpenStreetMap is enough here: the
  /// point is already exact, only the administrative names are missing, and
  /// those it does know. Returns null rather than throwing — a missing name
  /// must never block saving a customer.
  Future<GeocodingResult?> reverse(LatLng point, {String language = 'fr'}) async {
    final uri = Uri.parse('${AppConfig.geocodingUrl}/reverse').replace(
      queryParameters: {
        'lat': point.latitude.toString(),
        'lon': point.longitude.toString(),
        'format': 'jsonv2',
        'addressdetails': '1',
        'zoom': '16',
        'accept-language': language,
      },
    );
    try {
      final response = await _client
          .get(uri, headers: {'User-Agent': '${AppConfig.userAgentPackage} (customer directory)'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;
      final m = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final address = (m['address'] as Map?)?.cast<String, dynamic>() ?? const {};
      final road = (address['road'] ?? address['neighbourhood'] ?? address['suburb']) as String?;
      return GeocodingResult(
        label: m['display_name'] as String? ?? '',
        point: point,
        commune: (address['town'] ?? address['city'] ?? address['village'] ?? address['municipality']) as String?,
        wilaya: (address['state'] ?? address['province']) as String?,
        address: road,
      );
    } on Exception {
      return null;
    }
  }

  Future<List<GeocodingResult>> _searchNominatim(String text, {required String language}) async {
    final uri = Uri.parse('${AppConfig.geocodingUrl}/search').replace(
      queryParameters: {
        'q': text,
        'format': 'jsonv2',
        'addressdetails': '1',
        'limit': '8',
        'countrycodes': AppConfig.geocodingCountries,
        'accept-language': language,
      },
    );
    final response = await _client
        .get(uri, headers: {'User-Agent': '${AppConfig.userAgentPackage} (customer directory)'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw GeocodingException('HTTP ${response.statusCode}');
    }
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List;
    return list.map((raw) {
      final m = raw as Map<String, dynamic>;
      final address = (m['address'] as Map?)?.cast<String, dynamic>() ?? const {};
      return GeocodingResult(
        label: m['display_name'] as String? ?? text,
        point: LatLng(double.parse(m['lat'] as String), double.parse(m['lon'] as String)),
        commune: (address['town'] ?? address['city'] ?? address['village'] ?? address['municipality']) as String?,
        wilaya: (address['state'] ?? address['province']) as String?,
      );
    }).toList();
  }
}

class GeocodingException implements Exception {
  GeocodingException(this.message);
  final String message;
  @override
  String toString() => 'GeocodingException: $message';
}

enum LocationFailure { serviceDisabled, denied, deniedForever, timeout }

class LocationResult {
  const LocationResult.success(this.point) : failure = null;
  const LocationResult.failed(this.failure) : point = null;
  final LatLng? point;
  final LocationFailure? failure;
}

/// The device position. Permission is requested only when the user taps a
/// "my location" control, never at start-up.
class LocationService {
  const LocationService();

  Future<LocationResult> currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return const LocationResult.failed(LocationFailure.serviceDisabled);
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) return const LocationResult.failed(LocationFailure.denied);
    if (permission == LocationPermission.deniedForever) {
      return const LocationResult.failed(LocationFailure.deniedForever);
    }
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
      );
      return LocationResult.success(LatLng(pos.latitude, pos.longitude));
    } on Exception {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return LocationResult.success(LatLng(last.latitude, last.longitude));
      return const LocationResult.failed(LocationFailure.timeout);
    }
  }

  Future<void> openSettings() => Geolocator.openAppSettings();

  static double distanceMeters(LatLng a, LatLng b) => const Distance().as(LengthUnit.Meter, a, b);
}

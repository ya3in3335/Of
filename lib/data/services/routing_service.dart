import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../../core/config/app_config.dart';
import '../../core/errors/app_exception.dart';

/// A driving route drawn on the map, rather than handed to another app.
class DrivingRoute {
  const DrivingRoute({
    required this.points,
    required this.meters,
    required this.seconds,
    required this.destination,
  });

  /// The road geometry, in order, for the map's polyline.
  final List<LatLng> points;
  final double meters;
  final double seconds;
  final LatLng destination;
}

/// Asks a public OSRM server for the road between two points.
///
/// No key and no account, which is why it is the default here; in exchange it
/// is a shared best-effort service. If it ever gets slow or refuses, the route
/// simply does not draw and the external maps app is still one tap away.
class RoutingService {
  const RoutingService(this._client);

  final http.Client _client;

  Future<DrivingRoute> drive({required LatLng from, required LatLng to}) async {
    final uri = Uri.parse(
      '${AppConfig.routingBaseUrl}/route/v1/driving/'
      '${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson&alternatives=false&steps=false',
    );
    try {
      final res = await _client.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw const AppException(AppErrorKind.unknown);
      }
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      if (json['code'] != 'Ok') throw const AppException(AppErrorKind.notFound);

      final routes = (json['routes'] as List?) ?? const [];
      if (routes.isEmpty) throw const AppException(AppErrorKind.notFound);
      final route = routes.first as Map<String, dynamic>;

      final coords = ((route['geometry'] as Map<String, dynamic>)['coordinates'] as List)
          .cast<List>()
          // GeoJSON is longitude first.
          .map((c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()))
          .toList();
      if (coords.isEmpty) throw const AppException(AppErrorKind.notFound);

      return DrivingRoute(
        points: coords,
        meters: (route['distance'] as num).toDouble(),
        seconds: (route['duration'] as num).toDouble(),
        destination: to,
      );
    } on AppException {
      rethrow;
    } catch (e) {
      throw AppException.from(e);
    }
  }
}

final routingServiceProvider = Provider<RoutingService>(
  (ref) => RoutingService(http.Client()),
);

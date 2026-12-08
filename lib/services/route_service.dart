import 'dart:convert';

import 'package:gps_mock/utils/constants.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

class RouteResult {
  final List<LatLng> points;
  final double distanceMeters;

  /// The realistic driving duration estimated by OSRM.
  final double osrmDurationSeconds;

  const RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.osrmDurationSeconds,
  });
}

class RouteException implements Exception {
  final String message;
  const RouteException(this.message);

  @override
  String toString() => message;
}

/// The points of a GPX file: a recorded track, route points or waypoints.
class GpxRoute {
  final List<LatLng> points;

  /// Seconds between the first and last track point, when the file has times.
  final double? recordedSeconds;

  const GpxRoute(this.points, {this.recordedSeconds});

  /// Parses GPX text. Uses `<trkpt>` when present, else `<rtept>`, else `<wpt>`.
  /// shortcut: regex instead of an XML parser — fine for GPX's flat point
  /// tags; switch to package:xml if namespaced/prefixed tags show up.
  static GpxRoute parse(String gpx) {
    for (final tag in const ['trkpt', 'rtept', 'wpt']) {
      final matches = RegExp(
        '<$tag\\b([^>]*?)(?:/>|>(.*?)</$tag>)',
        dotAll: true,
      ).allMatches(gpx);
      final points = <LatLng>[];
      final times = <DateTime>[];
      for (final m in matches) {
        final lat = _attr(m[1]!, 'lat');
        final lon = _attr(m[1]!, 'lon');
        if (lat == null || lon == null || lat.abs() > 90 || lon.abs() > 180) {
          continue;
        }
        points.add(LatLng(lat, lon));
        final time = RegExp(r'<time>\s*([^<]+?)\s*</time>').firstMatch(m[2] ?? '');
        final parsed = time == null ? null : DateTime.tryParse(time[1]!);
        if (parsed != null) times.add(parsed);
      }
      if (points.length < 2) continue;
      final seconds = tag == 'trkpt' && times.length >= 2
          ? times.last.difference(times.first).inSeconds.toDouble()
          : null;
      return GpxRoute(
        points,
        recordedSeconds: seconds != null && seconds > 0 ? seconds : null,
      );
    }
    throw const RouteException("No route found in this file — is it a GPX?");
  }

  static double? _attr(String attrs, String name) {
    final m = RegExp('\\b$name\\s*=\\s*["\']([^"\']+)["\']').firstMatch(attrs);
    return m == null ? null : double.tryParse(m[1]!.trim());
  }

  /// At most [max] points, evenly spread, always keeping the first and last.
  /// ponytail: even by index, not by distance; a dense track can lose a turn
  /// between samples — split into several requests if that matters.
  List<LatLng> sampled(int max) {
    if (points.length <= max) return points;
    return [
      for (var i = 0; i < max; i++)
        points[(i * (points.length - 1) / (max - 1)).round()],
    ];
  }

  /// The points joined by straight lines, as a ready-to-drive route. Without
  /// recorded times the default duration assumes 40 km/h.
  RouteResult toRouteResult() {
    const distance = Distance();
    var meters = 0.0;
    for (var i = 1; i < points.length; i++) {
      meters += distance.as(LengthUnit.Meter, points[i - 1], points[i]);
    }
    return RouteResult(
      points: points,
      distanceMeters: meters,
      osrmDurationSeconds: recordedSeconds ?? meters / (40 / 3.6),
    );
  }
}

/// Road routing backed by the public OSRM server (router.project-osrm.org) —
/// free, keyless, OpenStreetMap-based driving routes.
class RouteService {
  final http.Client _client = http.Client();

  /// Fetches one driving route through all [waypoints] in order (origin,
  /// any intermediate stops, destination). With a [googleKey] the route comes
  /// from Google's Routes API so it matches Google Maps; otherwise from OSRM.
  Future<RouteResult> fetchRoute(
    List<LatLng> waypoints, {
    String googleKey = '',
  }) async {
    assert(waypoints.length >= 2);
    if (googleKey.isNotEmpty) return _fetchGoogleRoute(waypoints, googleKey);
    final coords = waypoints
        .map((p) => "${p.longitude},${p.latitude}")
        .join(';');
    final uri = Uri.parse(
      "${AppConstants.osrmRouteBaseUrl}$coords"
      "?overview=full&geometries=geojson",
    );

    http.Response response;
    try {
      response = await _client
          .get(uri, headers: {'User-Agent': AppConstants.userAgent})
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const RouteException(
        "Could not reach the routing service — check your connection.",
      );
    }
    if (response.statusCode != 200) {
      throw RouteException(
        "Routing service error (HTTP ${response.statusCode}). Try again.",
      );
    }
    return parseOsrmResponse(response.body);
  }

  Future<RouteResult> _fetchGoogleRoute(
    List<LatLng> waypoints,
    String key,
  ) async {
    Map<String, Object> place(LatLng p) => {
          'location': {
            'latLng': {'latitude': p.latitude, 'longitude': p.longitude},
          },
        };
    final body = jsonEncode({
      'origin': place(waypoints.first),
      'destination': place(waypoints.last),
      'intermediates': [
        for (final p in waypoints.sublist(1, waypoints.length - 1)) place(p),
      ],
      'travelMode': 'DRIVE',
      // Traffic-aware is what the Google Maps app shows; it bills as Routes Pro.
      'routingPreference': 'TRAFFIC_AWARE',
      // The default overview polyline is simplified and cuts corners.
      'polylineQuality': 'HIGH_QUALITY',
    });

    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(AppConstants.googleRoutesUrl),
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': key,
              'X-Goog-FieldMask':
                  'routes.distanceMeters,routes.duration,routes.polyline.encodedPolyline',
            },
            body: body,
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const RouteException(
        "Could not reach Google Routes — check your connection.",
      );
    }
    return parseGoogleResponse(response.statusCode, response.body);
  }

  /// Parses a Routes API computeRoutes response.
  static RouteResult parseGoogleResponse(int statusCode, String body) {
    Map<String, dynamic> json;
    try {
      json = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      throw RouteException("Google Routes error (HTTP $statusCode).");
    }
    if (statusCode != 200) {
      final message = json['error']?['message'] as String?;
      throw RouteException(
        "Google Routes error (HTTP $statusCode)${message == null ? '' : ': $message'}",
      );
    }
    final routes = json['routes'] as List?;
    if (routes == null || routes.isEmpty) {
      throw const RouteException("No drivable route found between these points.");
    }
    final route = routes.first as Map<String, dynamic>;
    final encoded = route['polyline']?['encodedPolyline'] as String?;
    final points = encoded == null ? const <LatLng>[] : decodePolyline(encoded);
    if (points.length < 2) {
      throw const RouteException("The route geometry is missing.");
    }
    // Duration comes as a string like "1234s".
    final duration = (route['duration'] as String? ?? '0s').replaceAll('s', '');
    return RouteResult(
      points: points,
      distanceMeters: (route['distanceMeters'] as num? ?? 0).toDouble(),
      osrmDurationSeconds: double.tryParse(duration) ?? 0,
    );
  }

  /// Decodes Google's encoded polyline format (precision 5).
  static List<LatLng> decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0, lat = 0, lng = 0;
    int next() {
      var shift = 0, result = 0, b = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20);
      return (result & 1) != 0 ? ~(result >> 1) : result >> 1;
    }

    while (index < encoded.length) {
      lat += next();
      lng += next();
      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }

  /// Parses an OSRM route response (GeoJSON geometry).
  static RouteResult parseOsrmResponse(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    if (json['code'] != 'Ok') {
      throw const RouteException("No drivable route found between these points.");
    }
    final routes = json['routes'] as List?;
    if (routes == null || routes.isEmpty) {
      throw const RouteException("No drivable route found between these points.");
    }
    final route = routes.first as Map<String, dynamic>;
    final coords = route['geometry']?['coordinates'] as List?;
    if (coords == null || coords.length < 2) {
      throw const RouteException("The route geometry is missing.");
    }
    final points = coords
        .map<LatLng>(
          (c) => LatLng((c[1] as num).toDouble(), (c[0] as num).toDouble()),
        )
        .toList();
    return RouteResult(
      points: points,
      distanceMeters: (route['distance'] as num).toDouble(),
      osrmDurationSeconds: (route['duration'] as num).toDouble(),
    );
  }
}

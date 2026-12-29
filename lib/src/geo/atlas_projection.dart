import 'dart:math' as math;
import 'dart:ui';

import '../models/geo.dart';

/// Spherical Web Mercator (EPSG:3857) projection bounded to a regional basemap.
///
/// Matches the exact projection math used by `tool/build_basemaps.py`.
class AtlasProjection {
  AtlasProjection({
    required this.bounds,
    required this.mapSize,
  })  : _yMin = _mercatorY(bounds.minLat),
        _yMax = _mercatorY(bounds.maxLat);

  final GeoBounds bounds;
  final Size mapSize;

  final double _yMin;
  final double _yMax;

  double get _lonSpan => bounds.maxLon - bounds.minLon;
  double get _ySpan => _yMax - _yMin;

  /// Projects a WGS 84 [GeoPoint] into pixel coordinates within [mapSize].
  Offset project(GeoPoint point) {
    final x = ((point.lon - bounds.minLon) / _lonSpan) * mapSize.width;
    final clampedLat = point.lat.clamp(-85.0511, 85.0511);
    final y = ((_yMax - _mercatorY(clampedLat)) / _ySpan) * mapSize.height;
    return Offset(x, y);
  }

  /// Unprojects pixel coordinates in [mapSize] back into WGS 84 [GeoPoint].
  GeoPoint unproject(Offset mapPoint) {
    final lon = bounds.minLon + (mapPoint.dx / mapSize.width) * _lonSpan;
    final mercY = _yMax - (mapPoint.dy / mapSize.height) * _ySpan;
    final lat = _invMercatorY(mercY);
    return GeoPoint(lat, lon);
  }

  /// Approximate ground distance in meters represented by 1 map-space pixel
  /// at the given latitude.
  double metersPerMapPixel(double latDegrees) {
    const earthCircumferenceMeters = 40075016.68557849;
    final cosLat = math.cos(latDegrees * math.pi / 180.0).abs().clamp(0.01, 1.0);
    final totalLonMeters = earthCircumferenceMeters * cosLat * (_lonSpan / 360.0);
    return totalLonMeters / mapSize.width;
  }

  static double _mercatorY(double latDegrees) {
    final rad = latDegrees * math.pi / 180.0;
    return math.log(math.tan(math.pi / 4.0 + rad / 2.0));
  }

  static double _invMercatorY(double y) {
    return (2.0 * math.atan(math.exp(y)) - math.pi / 2.0) * 180.0 / math.pi;
  }
}

/// Great-circle distance between two geographic coordinates in kilometers
/// using the Haversine formula.
double haversineDistanceKm(GeoPoint a, GeoPoint b) {
  const earthRadiusKm = 6371.0088;
  final dLat = _toRadians(b.lat - a.lat);
  final dLon = _toRadians(b.lon - a.lon);
  final lat1 = _toRadians(a.lat);
  final lat2 = _toRadians(b.lat);

  final sinDLat = math.sin(dLat / 2.0);
  final sinDLon = math.sin(dLon / 2.0);
  final h = sinDLat * sinDLat +
      math.cos(lat1) * math.cos(lat2) * sinDLon * sinDLon;
  final c = 2.0 * math.atan2(math.sqrt(h), math.sqrt(math.max(0.0, 1.0 - h)));
  return earthRadiusKm * c;
}

/// Total great-circle length of a multi-point route in kilometers.
double polylineDistanceKm(List<GeoPoint> points) {
  if (points.length < 2) return 0.0;
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += haversineDistanceKm(points[i - 1], points[i]);
  }
  return total;
}

double _toRadians(double deg) => deg * math.pi / 180.0;

import 'package:flutter/foundation.dart';

/// A geographic coordinate in WGS 84 (EPSG:4326) degrees.
@immutable
class GeoPoint {
  const GeoPoint(this.lat, this.lon);

  final double lat;
  final double lon;

  factory GeoPoint.fromJson(Map<String, dynamic> json) {
    return GeoPoint(
      (json['lat'] as num).toDouble(),
      (json['lon'] as num).toDouble(),
    );
  }

  /// Parses compact `[lat, lon]` array format used in polylines/polygons.
  factory GeoPoint.fromLatLonList(List<dynamic> list) {
    return GeoPoint(
      (list[0] as num).toDouble(),
      (list[1] as num).toDouble(),
    );
  }

  Map<String, dynamic> toJson() => {'lat': lat, 'lon': lon};

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeoPoint && lat == other.lat && lon == other.lon;

  @override
  int get hashCode => Object.hash(lat, lon);

  @override
  String toString() => 'GeoPoint(${lat.toStringAsFixed(4)}, ${lon.toStringAsFixed(4)})';
}

/// Rectangular geographic bounding box in WGS 84 degrees.
@immutable
class GeoBounds {
  const GeoBounds({
    required this.minLat,
    required this.maxLat,
    required this.minLon,
    required this.maxLon,
  });

  final double minLat;
  final double maxLat;
  final double minLon;
  final double maxLon;

  factory GeoBounds.fromJson(Map<String, dynamic> json) {
    return GeoBounds(
      minLat: (json['minLat'] as num).toDouble(),
      maxLat: (json['maxLat'] as num).toDouble(),
      minLon: (json['minLon'] as num).toDouble(),
      maxLon: (json['maxLon'] as num).toDouble(),
    );
  }

  GeoPoint get center => GeoPoint(
        (minLat + maxLat) / 2.0,
        (minLon + maxLon) / 2.0,
      );

  bool contains(GeoPoint p) =>
      p.lat >= minLat && p.lat <= maxLat && p.lon >= minLon && p.lon <= maxLon;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GeoBounds &&
          minLat == other.minLat &&
          maxLat == other.maxLat &&
          minLon == other.minLon &&
          maxLon == other.maxLon;

  @override
  int get hashCode => Object.hash(minLat, maxLat, minLon, maxLon);
}

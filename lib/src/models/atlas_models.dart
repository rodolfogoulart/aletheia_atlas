import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'geo.dart';

bool _isPt(Locale? locale) => locale?.languageCode.toLowerCase() == 'pt';

/// Normalized category of a biblical place.
enum AtlasPlaceType {
  city,
  region,
  mountain,
  river,
  water,
  wilderness,
  island,
  landmark;

  static AtlasPlaceType fromString(String? value) {
    return AtlasPlaceType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => AtlasPlaceType.city,
    );
  }
}

/// Scholarly confidence level for a place's geographic identification
/// (derived from OpenBible.info scores).
enum PlaceConfidence {
  secure,
  probable,
  proposed;

  static PlaceConfidence fromString(String? value) {
    return PlaceConfidence.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PlaceConfidence.probable,
    );
  }
}

/// Optional higher-resolution tile pyramid layer covering a sub-region
/// (e.g., SRTM z=10 Holy Land detail overlaid automatically at deep zoom).
@immutable
class AtlasDetailTileLayer {
  const AtlasDetailTileLayer({
    required this.id,
    required this.tileAssetTemplate,
    required this.tileCols,
    required this.tileRows,
    required this.minZoomScale,
    required this.bounds,
  });

  final String id;
  final String tileAssetTemplate;
  final int tileCols;
  final int tileRows;
  final double minZoomScale;
  final GeoBounds bounds;

  String tileAssetPath(int col, int row) {
    return tileAssetTemplate
        .replaceAll('{col}', '$col')
        .replaceAll('{row}', '$row');
  }

  factory AtlasDetailTileLayer.fromJson(Map<String, dynamic> json) {
    return AtlasDetailTileLayer(
      id: json['id'] as String,
      tileAssetTemplate: json['tileAssetTemplate'] as String,
      tileCols: (json['tileCols'] as num).toInt(),
      tileRows: (json['tileRows'] as num).toInt(),
      minZoomScale: (json['minZoomScale'] as num?)?.toDouble() ?? 1.15,
      bounds: GeoBounds.fromJson(json['bounds'] as Map<String, dynamic>),
    );
  }
}

/// Metadata for a unified or tiled regional WebP basemap.
@immutable
class AtlasBasemap {
  const AtlasBasemap({
    required this.id,
    required this.name,
    this.namePt,
    required this.assetPath,
    this.landMaskAssetPath,
    this.tileAssetTemplate,
    this.tileCols = 0,
    this.tileRows = 0,
    this.detailLayer,
    required this.width,
    required this.height,
    required this.bounds,
    required this.defaultCenter,
    this.defaultZoom = 1.0,
  });

  final String id;
  final String name;
  final String? namePt;
  final String assetPath;
  final String? landMaskAssetPath;
  final String? tileAssetTemplate;
  final int tileCols;
  final int tileRows;
  final AtlasDetailTileLayer? detailLayer;
  final double width;
  final double height;
  final GeoBounds bounds;
  final GeoPoint defaultCenter;
  final double defaultZoom;

  Size get size => Size(width, height);
  bool get hasTiles =>
      tileAssetTemplate != null && tileCols > 0 && tileRows > 0;

  String localizedName(Locale? locale) =>
      _isPt(locale) ? (namePt ?? name) : name;

  String tileAssetPath(int col, int row) {
    return tileAssetTemplate!
        .replaceAll('{col}', '$col')
        .replaceAll('{row}', '$row');
  }

  factory AtlasBasemap.fromJson(Map<String, dynamic> json) {
    return AtlasBasemap(
      id: json['id'] as String,
      name: json['name'] as String,
      namePt: json['namePt'] as String?,
      assetPath: json['assetPath'] as String,
      landMaskAssetPath: json['landMaskAssetPath'] as String?,
      tileAssetTemplate: json['tileAssetTemplate'] as String?,
      tileCols: (json['tileCols'] as num?)?.toInt() ?? 0,
      tileRows: (json['tileRows'] as num?)?.toInt() ?? 0,
      detailLayer: json['detailLayer'] != null
          ? AtlasDetailTileLayer.fromJson(
              json['detailLayer'] as Map<String, dynamic>,
            )
          : null,
      width: (json['width'] as num).toDouble(),
      height: (json['height'] as num).toDouble(),
      bounds: GeoBounds.fromJson(json['bounds'] as Map<String, dynamic>),
      defaultCenter:
          GeoPoint.fromJson(json['defaultCenter'] as Map<String, dynamic>),
      defaultZoom: (json['defaultZoom'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Real-world Wikimedia Commons photograph linked to an [AtlasPlace]
/// (loaded on demand over the network when the user taps "View photo").
@immutable
class AtlasPlacePhoto {
  const AtlasPlacePhoto({
    required this.url,
    required this.credit,
    this.license = '',
    this.description = '',
  });

  /// Direct Wikimedia Commons image URL (`file_url`).
  final String url;
  final String credit;
  final String license;
  final String description;

  factory AtlasPlacePhoto.fromJson(Map<String, dynamic> json) {
    return AtlasPlacePhoto(
      url: json['url'] as String,
      credit: json['credit'] as String? ?? 'Wikimedia Commons',
      license: json['license'] as String? ?? '',
      description: json['description'] as String? ?? '',
    );
  }
}

/// A biblical location with geographic coordinates and scripture metadata.
@immutable
class AtlasPlace {
  const AtlasPlace({
    required this.id,
    required this.slug,
    required this.name,
    required this.location,
    required this.type,
    this.subtype,
    required this.confidence,
    this.score = 0,
    this.verseCount = 0,
    this.books = const [],
    this.verses = const [],
    this.altNames = const [],
    this.modernName,
    this.wikidataId,
    this.bibleMapperLocId,
    this.yearStart,
    this.yearEnd,
    this.photos = const [],
  });

  final String id;
  final String slug;
  final String name;
  final GeoPoint location;
  final AtlasPlaceType type;

  /// Granular OpenBible type (e.g. `settlement`, `campsite`, `gate`, `spring`,
  /// `well`, `altar`, `fortification`, `valley`, `wadi`, `mountain range`).
  final String? subtype;

  final PlaceConfidence confidence;
  final int score;
  final int verseCount;
  final List<String> books;
  final List<String> verses;
  final List<String> altNames;
  final String? modernName;
  final String? wikidataId;

  /// Optional BibleMapper.com location ID for external ImageFinder linking.
  final int? bibleMapperLocId;

  final int? yearStart;
  final int? yearEnd;

  /// All linked Wikimedia Commons photographs for this biblical place.
  final List<AtlasPlacePhoto> photos;

  /// External URL to BibleMapper's ImageFinder for this place, if linked.
  Uri? get bibleMapperImageFinderUrl {
    final locId = bibleMapperLocId;
    if (locId == null) return null;
    final cleanName = name.replaceFirst(RegExp(r'\s+\d+$'), '');
    return Uri.parse(
      'https://biblemapper.com/imagefinder/index.html?&locid=$locId&locname=${Uri.encodeComponent(cleanName)}',
    );
  }

  /// True for major biblical cities/centers (`settlement` with >= 30 verse refs).
  bool get isMajorCity =>
      (subtype == null || subtype == 'settlement') &&
      type == AtlasPlaceType.city &&
      verseCount >= 30;

  /// Returns whether this place is historically attested during [era].
  bool isActiveInEra(AtlasEra era) {
    if (era.books.isNotEmpty && books.any(era.books.contains)) {
      return true;
    }
    if (yearStart != null && yearEnd != null) {
      return yearStart! <= era.yearEnd && yearEnd! >= era.yearStart;
    }
    return false;
  }

  factory AtlasPlace.fromJson(Map<String, dynamic> json) {
    return AtlasPlace(
      id: json['id'] as String,
      slug: json['slug'] as String? ?? json['id'] as String,
      name: json['name'] as String,
      location: GeoPoint(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      type: AtlasPlaceType.fromString(json['type'] as String?),
      subtype: json['subtype'] as String?,
      confidence: PlaceConfidence.fromString(json['confidence'] as String?),
      score: (json['score'] as num?)?.toInt() ?? 0,
      verseCount: (json['verseCount'] as num?)?.toInt() ?? 0,
      books: (json['books'] as List<dynamic>?)?.cast<String>() ?? const [],
      verses: (json['verses'] as List<dynamic>?)?.cast<String>() ?? const [],
      altNames: (json['altNames'] as List<dynamic>?)?.cast<String>() ?? const [],
      modernName: json['modernName'] as String?,
      wikidataId: json['wikidataId'] as String?,
      bibleMapperLocId: (json['bibleMapperLocId'] as num?)?.toInt(),
      yearStart: (json['yearStart'] as num?)?.toInt(),
      yearEnd: (json['yearEnd'] as num?)?.toInt(),
      photos: (json['photos'] as List<dynamic>?)
              ?.map((e) => AtlasPlacePhoto.fromJson(e as Map<String, dynamic>))
              .toList(growable: false) ??
          const [],
    );
  }

  AtlasPlace copyWith({
    String? name,
    List<String>? altNames,
    String? modernName,
    List<AtlasPlacePhoto>? photos,
  }) {
    return AtlasPlace(
      id: id,
      slug: slug,
      name: name ?? this.name,
      location: location,
      type: type,
      subtype: subtype,
      confidence: confidence,
      score: score,
      verseCount: verseCount,
      books: books,
      verses: verses,
      altNames: altNames ?? this.altNames,
      modernName: modernName ?? this.modernName,
      wikidataId: wikidataId,
      bibleMapperLocId: bibleMapperLocId,
      yearStart: yearStart,
      yearEnd: yearEnd,
      photos: photos ?? this.photos,
    );
  }
}

/// Optional verse excerpt returned by a host app's [AtlasDataSource].
@immutable
class AtlasVerseExcerpt {
  const AtlasVerseExcerpt({
    required this.reference,
    required this.text,
    this.translation,
  });

  final String reference;
  final String text;
  final String? translation;
}

/// A historical biblical event linked to a place (from Viz.Bible).
@immutable
class AtlasPlaceEvent {
  const AtlasPlaceEvent({
    required this.title,
    this.year,
  });

  final String title;
  final int? year;

  factory AtlasPlaceEvent.fromJson(Map<String, dynamic> json) {
    return AtlasPlaceEvent(
      title: json['title'] as String,
      year: (json['year'] as num?)?.toInt(),
    );
  }
}

/// Enriched place details loaded on demand when a user selects a place
/// (combining Viz.Bible, Easton's Bible Dictionary, Pleiades, or host app DB).
@immutable
class AtlasPlaceDetail {
  const AtlasPlaceDetail({
    required this.place,
    this.description,
    this.verseExcerpts = const [],
    this.events = const [],
    this.peopleBorn = const [],
    this.peopleDied = const [],
    this.peopleVisited = const [],
    this.booksWritten = const [],
    this.ancientNames = const [],
    this.pleiadesUrl,
    this.imageUrl,
    this.imageCredit,
    this.extra = const {},
  });

  final AtlasPlace place;
  final String? description;
  final List<AtlasVerseExcerpt> verseExcerpts;
  final List<AtlasPlaceEvent> events;
  final List<String> peopleBorn;
  final List<String> peopleDied;
  final List<String> peopleVisited;
  final List<String> booksWritten;
  final List<String> ancientNames;
  final Uri? pleiadesUrl;
  final String? imageUrl;
  final String? imageCredit;
  final Map<String, dynamic> extra;

  bool get hasPeople =>
      peopleBorn.isNotEmpty ||
      peopleDied.isNotEmpty ||
      peopleVisited.isNotEmpty;
}

enum AtlasRoadType { main, secondary }

enum AtlasRoadCertainty { certain, conjectured, hypothetical }

/// A simplified Roman road segment from Itiner-e.
@immutable
class AtlasRoad {
  const AtlasRoad({
    required this.type,
    required this.certainty,
    required this.points,
  });

  final AtlasRoadType type;
  final AtlasRoadCertainty certainty;
  final List<GeoPoint> points;

  factory AtlasRoad.fromJson(Map<String, dynamic> json) {
    final t = json['t'] as String?;
    final c = json['c'] as String?;
    final rawPts = json['p'] as List<dynamic>;
    return AtlasRoad(
      type: t == 'm' ? AtlasRoadType.main : AtlasRoadType.secondary,
      certainty: switch (c) {
        'c' => AtlasRoadCertainty.certain,
        'h' => AtlasRoadCertainty.hypothetical,
        _ => AtlasRoadCertainty.conjectured,
      },
      points: rawPts
          .map((e) => GeoPoint.fromLatLonList(e as List<dynamic>))
          .toList(growable: false),
    );
  }
}

/// A river polyline from Natural Earth.
@immutable
class AtlasRiver {
  const AtlasRiver({
    required this.name,
    this.namePt,
    required this.rank,
    required this.points,
  });

  final String name;
  final String? namePt;
  final int rank;
  final List<GeoPoint> points;

  String localizedName(Locale? locale) =>
      _isPt(locale) ? (namePt ?? name) : name;

  factory AtlasRiver.fromJson(Map<String, dynamic> json) {
    final rawPts = json['p'] as List<dynamic>;
    return AtlasRiver(
      name: json['name'] as String? ?? '',
      namePt: json['namePt'] as String?,
      rank: (json['rank'] as num?)?.toInt() ?? 5,
      points: rawPts
          .map((e) => GeoPoint.fromLatLonList(e as List<dynamic>))
          .toList(growable: false),
    );
  }
}

/// A historical empire/territory polygon associated with an [AtlasEra].
@immutable
class AtlasEraPolygon {
  const AtlasEraPolygon({
    required this.label,
    this.labelPt,
    required this.color,
    required this.points,
  });

  final String label;
  final String? labelPt;
  final Color color;
  final List<GeoPoint> points;

  String localizedLabel(Locale? locale) =>
      _isPt(locale) ? (labelPt ?? label) : label;

  factory AtlasEraPolygon.fromJson(Map<String, dynamic> json) {
    final rawPts = json['points'] as List<dynamic>;
    return AtlasEraPolygon(
      label: json['label'] as String? ?? '',
      labelPt: json['labelPt'] as String?,
      color: _parseHexColor(json['color'] as String? ?? '#8C6350'),
      points: rawPts
          .map((e) => GeoPoint.fromLatLonList(e as List<dynamic>))
          .toList(growable: false),
    );
  }
}

/// A biblical historical period for timeline filtering and empire overlays.
@immutable
class AtlasEra {
  const AtlasEra({
    required this.id,
    required this.name,
    this.namePt,
    required this.yearStart,
    required this.yearEnd,
    this.books = const [],
    this.description = '',
    this.descriptionPt,
    this.polygons = const [],
  });

  final String id;
  final String name;
  final String? namePt;
  final int yearStart;
  final int yearEnd;
  final List<String> books;
  final String description;
  final String? descriptionPt;
  final List<AtlasEraPolygon> polygons;

  /// Roman road network (Itiner-e) becomes historically relevant from 63 BC onward.
  bool get hasRomanRoads => yearEnd >= -63;

  String localizedName(Locale? locale) =>
      _isPt(locale) ? (namePt ?? name) : name;

  String localizedDescription(Locale? locale) =>
      _isPt(locale) ? (descriptionPt ?? description) : description;

  factory AtlasEra.fromJson(Map<String, dynamic> json) {
    return AtlasEra(
      id: json['id'] as String,
      name: json['name'] as String,
      namePt: json['namePt'] as String?,
      yearStart: (json['yearStart'] as num).toInt(),
      yearEnd: (json['yearEnd'] as num).toInt(),
      books: (json['books'] as List<dynamic>?)?.cast<String>() ?? const [],
      description: json['description'] as String? ?? '',
      descriptionPt: json['descriptionPt'] as String?,
      polygons: (json['polygons'] as List<dynamic>?)
              ?.map((e) => AtlasEraPolygon.fromJson(e as Map<String, dynamic>))
              .toList(growable: false) ??
          const [],
    );
  }
}

/// A stop along a curated biblical journey.
@immutable
class AtlasJourneyStop {
  const AtlasJourneyStop({
    required this.placeId,
    required this.name,
    this.namePt,
    required this.location,
    this.note = '',
    this.notePt,
    this.ref = '',
  });

  final String placeId;
  final String name;
  final String? namePt;
  final GeoPoint location;
  final String note;
  final String? notePt;
  final String ref;

  String localizedName(Locale? locale) =>
      _isPt(locale) ? (namePt ?? name) : name;

  String localizedNote(Locale? locale) =>
      _isPt(locale) ? (notePt ?? note) : note;

  factory AtlasJourneyStop.fromJson(Map<String, dynamic> json) {
    return AtlasJourneyStop(
      placeId: json['placeId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      namePt: json['namePt'] as String?,
      location: GeoPoint(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      note: json['note'] as String? ?? '',
      notePt: json['notePt'] as String?,
      ref: json['ref'] as String? ?? '',
    );
  }
}

/// A curated stop-by-stop biblical journey (e.g. Abraham, Exodus, Paul).
@immutable
class AtlasJourney {
  const AtlasJourney({
    required this.id,
    required this.name,
    this.namePt,
    required this.eraId,
    required this.color,
    required this.stops,
    this.description = '',
    this.descriptionPt,
  });

  final String id;
  final String name;
  final String? namePt;
  final String eraId;
  final Color color;
  final List<AtlasJourneyStop> stops;
  final String description;
  final String? descriptionPt;

  String localizedName(Locale? locale) =>
      _isPt(locale) ? (namePt ?? name) : name;

  String localizedDescription(Locale? locale) =>
      _isPt(locale) ? (descriptionPt ?? description) : description;

  factory AtlasJourney.fromJson(Map<String, dynamic> json) {
    return AtlasJourney(
      id: json['id'] as String,
      name: json['name'] as String,
      namePt: json['namePt'] as String?,
      eraId: json['eraId'] as String? ?? '',
      color: _parseHexColor(json['color'] as String? ?? '#9C4A2F'),
      description: json['description'] as String? ?? '',
      descriptionPt: json['descriptionPt'] as String?,
      stops: (json['stops'] as List<dynamic>?)
              ?.map((e) => AtlasJourneyStop.fromJson(e as Map<String, dynamic>))
              .toList(growable: false) ??
          const [],
    );
  }
}

Color _parseHexColor(String hex) {
  final cleaned = hex.replaceFirst('#', '');
  final value = int.tryParse(
        cleaned.length == 6 ? 'FF$cleaned' : cleaned,
        radix: 16,
      ) ??
      0xFF8C6350;
  return Color(value);
}

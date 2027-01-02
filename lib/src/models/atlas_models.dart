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

/// A historical battle or siege linked to a biblical place (from History Globe, CC BY 4.0).
@immutable
class AtlasBattle {
  const AtlasBattle({
    required this.id,
    required this.placeId,
    required this.title,
    this.year,
    this.sides,
    this.outcome,
    this.ref,
  });

  final String id;
  final String placeId;
  final String title;
  final int? year;
  final String? sides;
  final String? outcome;
  final String? ref;

  factory AtlasBattle.fromJson(Map<String, dynamic> json) {
    return AtlasBattle(
      id: json['id'] as String,
      placeId: json['placeId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      year: (json['year'] as num?)?.toInt(),
      sides: json['sides'] as String?,
      outcome: json['outcome'] as String?,
      ref: json['ref'] as String?,
    );
  }
}

/// Extra-biblical ancient author citation for a place (Josephus, Tacitus,
/// Herodotus, Strabo, etc., from History Globe, CC BY 4.0).
@immutable
class AtlasAncientSource {
  const AtlasAncientSource({
    required this.author,
    required this.work,
    required this.summary,
    this.passage,
    this.url,
  });

  final String author;
  final String work;
  final String summary;
  final String? passage;
  final Uri? url;

  factory AtlasAncientSource.fromJson(Map<String, dynamic> json) {
    final rawUrl = json['url'] as String?;
    return AtlasAncientSource(
      author: json['author'] as String? ?? '',
      work: json['work'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      passage: json['passage'] as String?,
      url: rawUrl != null && rawUrl.isNotEmpty ? Uri.tryParse(rawUrl) : null,
    );
  }
}

/// Historical polity/empire that ruled over a place during a specific [AtlasEra].
@immutable
class AtlasPlaceRuler {
  const AtlasPlaceRuler({
    required this.era,
    required this.empireLabel,
    required this.color,
  });

  final AtlasEra era;
  final String empireLabel;
  final Color color;
}

/// Localized overlay for a single [AtlasBattle].
@immutable
class AtlasBattleL10n {
  const AtlasBattleL10n({this.title, this.sides, this.outcome});

  final String? title;
  final String? sides;
  final String? outcome;

  factory AtlasBattleL10n.fromJson(Map<String, dynamic> json) {
    return AtlasBattleL10n(
      title: json['title'] as String?,
      sides: json['sides'] as String?,
      outcome: json['outcome'] as String?,
    );
  }
}

/// Enriched place details loaded on demand when a user selects a place
/// (combining Viz.Bible, Easton's Bible Dictionary, Pleiades, History Globe, or host app DB).
@immutable
class AtlasPlaceDetail {
  const AtlasPlaceDetail({
    required this.place,
    this.description,
    this.verseExcerpts = const [],
    this.events = const [],
    this.battles = const [],
    this.ancientSources = const [],
    this.peopleBorn = const [],
    this.peopleDied = const [],
    this.peopleVisited = const [],
    this.peopleBornIds = const [],
    this.peopleDiedIds = const [],
    this.peopleVisitedIds = const [],
    this.booksWritten = const [],
    this.ancientNames = const [],
    this.photos = const [],
    this.pleiadesUrl,
    this.imageUrl,
    this.imageCredit,
    this.extra = const {},
  });

  final AtlasPlace place;
  final String? description;
  final List<AtlasVerseExcerpt> verseExcerpts;
  final List<AtlasPlaceEvent> events;
  final List<AtlasBattle> battles;
  final List<AtlasAncientSource> ancientSources;
  final List<String> peopleBorn;
  final List<String> peopleDied;
  final List<String> peopleVisited;
  final List<String> peopleBornIds;
  final List<String> peopleDiedIds;
  final List<String> peopleVisitedIds;
  final List<String> booksWritten;
  final List<String> ancientNames;
  final List<AtlasPlacePhoto> photos;
  final Uri? pleiadesUrl;
  final String? imageUrl;
  final String? imageCredit;
  final Map<String, dynamic> extra;

  bool get hasTimeline => events.isNotEmpty || battles.isNotEmpty;

  bool get hasPeople =>
      peopleBorn.isNotEmpty ||
      peopleDied.isNotEmpty ||
      peopleVisited.isNotEmpty ||
      peopleBornIds.isNotEmpty ||
      peopleDiedIds.isNotEmpty ||
      peopleVisitedIds.isNotEmpty;
}

/// Reference to a family relative of an [AtlasPerson], optionally linked by [id].
@immutable
class AtlasPersonRelative {
  const AtlasPersonRelative({required this.name, this.id});

  final String name;
  final String? id;

  factory AtlasPersonRelative.fromJson(Map<String, dynamic> json) {
    return AtlasPersonRelative(
      name: json['name'] as String? ?? '',
      id: json['id'] as String?,
    );
  }
}

/// A dated historical event or battle rendered as a tick on the Timeline bar.
@immutable
class AtlasTimelineEvent {
  const AtlasTimelineEvent({
    required this.id,
    required this.year,
    required this.title,
    this.isBattle = false,
    this.placeId,
  });

  final String id;
  final int year;
  final String title;
  final bool isBattle;
  final String? placeId;

  factory AtlasTimelineEvent.fromJson(Map<String, dynamic> json) {
    return AtlasTimelineEvent(
      id: json['id'] as String,
      year: (json['year'] as num).toInt(),
      title: json['title'] as String? ?? '',
      isBattle: json['isBattle'] as bool? ?? false,
      placeId: json['placeId'] as String?,
    );
  }
}

/// A place where a biblical person lived or acted, paired with its first
/// canonical USFM scripture reference (e.g. `1SA 16:1`).
@immutable
class AtlasPersonPlaceRef {
  const AtlasPersonPlaceRef({required this.placeId, this.ref});

  final String placeId;
  final String? ref;

  factory AtlasPersonPlaceRef.fromJson(Map<String, dynamic> json) {
    return AtlasPersonPlaceRef(
      placeId: json['placeId'] as String? ?? '',
      ref: json['ref'] as String?,
    );
  }
}

/// Rich biblical person record linked to atlas places (from Viz.Bible / Easton's / History Globe).
@immutable
class AtlasPerson {
  const AtlasPerson({
    required this.id,
    this.idViz,
    required this.name,
    this.displayTitle,
    this.alsoCalled = const [],
    this.gender,
    this.verseCount = 0,
    this.birthYear,
    this.deathYear,
    this.birthPlaceId,
    this.deathPlaceId,
    this.father,
    this.mother,
    this.partners = const [],
    this.children = const [],
    this.lineage = const [],
    this.lineageSkipped = 0,
    this.summary,
    this.placeIds = const [],
    this.livedPlaces = const [],
  });

  final String id;
  final String? idViz;
  final String name;
  final String? displayTitle;
  final List<String> alsoCalled;
  final String? gender;
  final int verseCount;
  final int? birthYear;
  final int? deathYear;
  final String? birthPlaceId;
  final String? deathPlaceId;
  final AtlasPersonRelative? father;
  final AtlasPersonRelative? mother;
  final List<AtlasPersonRelative> partners;
  final List<AtlasPersonRelative> children;
  final List<AtlasPersonRelative> lineage;
  final int lineageSkipped;
  final String? summary;
  final List<String> placeIds;
  final List<AtlasPersonPlaceRef> livedPlaces;

  bool get hasFamily =>
      father != null ||
      mother != null ||
      partners.isNotEmpty ||
      children.isNotEmpty ||
      lineage.isNotEmpty;

  factory AtlasPerson.fromJson(Map<String, dynamic> json) {
    List<AtlasPersonRelative> parseRelList(String key) {
      final raw = json[key] as List<dynamic>?;
      if (raw == null) return const [];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(AtlasPersonRelative.fromJson)
          .toList(growable: false);
    }

    AtlasPersonRelative? parseRel(String key) {
      final raw = json[key];
      return raw is Map<String, dynamic>
          ? AtlasPersonRelative.fromJson(raw)
          : null;
    }

    return AtlasPerson(
      id: json['id'] as String,
      idViz: json['id_viz'] as String?,
      name: json['name'] as String,
      displayTitle: json['displayTitle'] as String?,
      alsoCalled:
          (json['alsoCalled'] as List<dynamic>?)?.cast<String>() ?? const [],
      gender: json['gender'] as String?,
      verseCount: (json['verseCount'] as num?)?.toInt() ?? 0,
      birthYear: (json['birthYear'] as num?)?.toInt(),
      deathYear: (json['deathYear'] as num?)?.toInt(),
      birthPlaceId: json['birthPlaceId'] as String?,
      deathPlaceId: json['deathPlaceId'] as String?,
      father: parseRel('father'),
      mother: parseRel('mother'),
      partners: parseRelList('partners'),
      children: parseRelList('children'),
      lineage: parseRelList('lineage'),
      lineageSkipped: (json['lineageSkipped'] as num?)?.toInt() ?? 0,
      summary: json['summary'] as String?,
      placeIds:
          (json['placeIds'] as List<dynamic>?)?.cast<String>() ?? const [],
      livedPlaces: (json['livedPlaces'] as List<dynamic>?)
              ?.whereType<Map<String, dynamic>>()
              .map(AtlasPersonPlaceRef.fromJson)
              .toList(growable: false) ??
          const [],
    );
  }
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

/// Localized overlay for a single [AtlasEra] loaded from `assets/data/l10n/<lang>/eras.json`.
@immutable
class AtlasEraL10n {
  const AtlasEraL10n({
    this.name,
    this.description,
    this.polygons = const {},
  });

  final String? name;
  final String? description;

  /// Map of English polygon label -> localized polygon label.
  final Map<String, String> polygons;

  factory AtlasEraL10n.fromJson(Map<String, dynamic> json) {
    final polys = (json['polygons'] as Map<String, dynamic>?)?.map(
          (k, v) => MapEntry(k, v.toString()),
        ) ??
        const <String, String>{};
    return AtlasEraL10n(
      name: json['name'] as String?,
      description: json['description'] as String?,
      polygons: polys,
    );
  }
}

/// Localized overlay for a single [AtlasJourneyStop].
@immutable
class AtlasJourneyStopL10n {
  const AtlasJourneyStopL10n({this.name, this.note});

  final String? name;
  final String? note;

  factory AtlasJourneyStopL10n.fromJson(Map<String, dynamic> json) {
    return AtlasJourneyStopL10n(
      name: json['name'] as String?,
      note: json['note'] as String?,
    );
  }
}

/// Localized overlay for a single [AtlasJourney] loaded from `assets/data/l10n/<lang>/journeys.json`.
@immutable
class AtlasJourneyL10n {
  const AtlasJourneyL10n({
    this.name,
    this.description,
    this.stops = const {},
  });

  final String? name;
  final String? description;

  /// Map of stop index (0-based) -> localized stop name/note.
  final Map<int, AtlasJourneyStopL10n> stops;

  factory AtlasJourneyL10n.fromJson(Map<String, dynamic> json) {
    final rawStops = json['stops'] as Map<String, dynamic>? ?? const {};
    final parsedStops = <int, AtlasJourneyStopL10n>{};
    for (final entry in rawStops.entries) {
      final idx = int.tryParse(entry.key);
      if (idx != null && entry.value is Map<String, dynamic>) {
        parsedStops[idx] =
            AtlasJourneyStopL10n.fromJson(entry.value as Map<String, dynamic>);
      }
    }
    return AtlasJourneyL10n(
      name: json['name'] as String?,
      description: json['description'] as String?,
      stops: parsedStops,
    );
  }
}

/// Localized overlay for place knowledge (`summary`, deduplicated `events`,
/// `people`, and `books`) loaded from `assets/data/l10n/<lang>/knowledge.json`.
@immutable
class AtlasKnowledgeL10n {
  const AtlasKnowledgeL10n({
    this.summaries = const {},
    this.events = const {},
    this.people = const {},
    this.books = const {},
  });

  const AtlasKnowledgeL10n.empty()
      : summaries = const {},
        events = const {},
        people = const {},
        books = const {};

  final Map<String, String> summaries;
  final Map<String, String> events;
  final Map<String, String> people;
  final Map<String, String> books;

  factory AtlasKnowledgeL10n.fromJson(Map<String, dynamic> json) {
    Map<String, String> readStrMap(String key) {
      final raw = json[key] as Map<String, dynamic>?;
      if (raw == null) return const {};
      return raw.map((k, v) => MapEntry(k, v.toString()));
    }

    return AtlasKnowledgeL10n(
      summaries: readStrMap('summaries'),
      events: readStrMap('events'),
      people: readStrMap('people'),
      books: readStrMap('books'),
    );
  }
}

/// Localized overlay for a single [AtlasPerson] (`name` and `summary`).
@immutable
class AtlasPersonL10n {
  const AtlasPersonL10n({this.name, this.summary});

  final String? name;
  final String? summary;

  factory AtlasPersonL10n.fromJson(Map<String, dynamic> json) {
    return AtlasPersonL10n(
      name: json['name'] as String?,
      summary: json['summary'] as String?,
    );
  }
}

/// Complete multi-language overlay bundle for a given [Locale], loaded on demand
/// from `assets/data/l10n/<lang>/`. Any missing entry falls back to English.
@immutable
class AtlasLocaleBundle {
  const AtlasLocaleBundle({
    required this.languageCode,
    this.places = const {},
    this.knowledge = const AtlasKnowledgeL10n.empty(),
    this.people = const {},
    this.battles = const {},
    this.ancientSources = const {},
    this.timelineEvents = const {},
    this.eras = const {},
    this.journeys = const {},
    this.rivers = const {},
    this.basemaps = const {},
  });

  const AtlasLocaleBundle.empty([this.languageCode = 'en'])
      : places = const {},
        knowledge = const AtlasKnowledgeL10n.empty(),
        people = const {},
        battles = const {},
        ancientSources = const {},
        timelineEvents = const {},
        eras = const {},
        journeys = const {},
        rivers = const {},
        basemaps = const {};

  final String languageCode;
  final Map<String, String> places;
  final AtlasKnowledgeL10n knowledge;
  final Map<String, AtlasPersonL10n> people;
  final Map<String, AtlasBattleL10n> battles;
  final Map<String, List<AtlasAncientSource>> ancientSources;
  final Map<String, String> timelineEvents;
  final Map<String, AtlasEraL10n> eras;
  final Map<String, AtlasJourneyL10n> journeys;
  final Map<String, String> rivers;
  final Map<String, String> basemaps;

  String? personName(String personId) =>
      people[personId]?.name ?? knowledge.people[personId];
  String? personSummary(String personId) => people[personId]?.summary;

  String? eraName(String eraId) => eras[eraId]?.name;
  String? eraDescription(String eraId) => eras[eraId]?.description;
  String? eraPolygonLabel(String eraId, String enLabel) =>
      eras[eraId]?.polygons[enLabel];

  String? journeyName(String journeyId) => journeys[journeyId]?.name;
  String? journeyDescription(String journeyId) =>
      journeys[journeyId]?.description;
  String? journeyStopName(String journeyId, int stopIndex) =>
      journeys[journeyId]?.stops[stopIndex]?.name;
  String? journeyStopNote(String journeyId, int stopIndex) =>
      journeys[journeyId]?.stops[stopIndex]?.note;

  String? riverName(String enName) => rivers[enName];
  String? basemapName(String basemapId) => basemaps[basemapId];
}

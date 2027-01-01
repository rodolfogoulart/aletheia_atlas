import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import '../models/atlas_models.dart';

/// Pluggable data source contract for [AletheiaAtlas].
///
/// The package ships with [AssetAtlasDataSource] for zero-configuration offline
/// usage. Host apps (such as Aletheia) can extend [DelegatingAtlasDataSource]
/// to override only the methods they want to enrich from a local Bible database
/// (for example localized place names or verse texts in the active translation).
abstract interface class AtlasDataSource {
  Future<List<AtlasBasemap>> loadBasemaps();
  Future<ui.Image> loadBasemapImage(AtlasBasemap basemap);
  Future<ui.Image?> loadLandMaskImage(
    AtlasBasemap basemap, {
    int? targetWidth,
  });
  Future<ui.Image?> loadBasemapTile(
    AtlasBasemap basemap,
    int col,
    int row, {
    int? targetWidth,
  });
  Future<ui.Image?> loadDetailTile(
    AtlasDetailTileLayer layer,
    int col,
    int row, {
    int? targetWidth,
  });
  Future<List<AtlasPlace>> loadPlaces();
  Future<Map<String, String>> loadPlaceTranslations(ui.Locale locale);
  /// Full untruncated verse index keyed by USFM book -> chapter -> verse -> placeIds.
  Future<Map<String, Map<String, Map<String, List<String>>>>> loadVerseIndex();
  Future<List<AtlasRiver>> loadRivers();
  Future<List<AtlasRoad>> loadRoads({required String basemapId});
  Future<List<AtlasEra>> loadEras();
  Future<List<AtlasJourney>> loadJourneys();

  /// Loads enriched details for a selected place (descriptions, events, people,
  /// books written, ancient names, Pleiades link, verse texts, user notes).
  Future<AtlasPlaceDetail?> loadPlaceDetail(
    AtlasPlace place, {
    ui.Locale? locale,
  });
}

/// Default offline [AtlasDataSource] reading bundled JSON & WebP assets.
///
/// Works identically on Mobile, Desktop, and Web via [AssetBundle].
class AssetAtlasDataSource implements AtlasDataSource {
  AssetAtlasDataSource({
    AssetBundle? bundle,
    this.packageName = 'aletheia_atlas',
  }) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;
  final String? packageName;

  List<AtlasBasemap>? _basemapsCache;
  List<AtlasPlace>? _placesCache;
  Map<String, Map<String, Map<String, List<String>>>>? _verseIndexCache;
  List<AtlasRiver>? _riversCache;
  List<AtlasEra>? _erasCache;
  List<AtlasJourney>? _journeysCache;
  final Map<String, Map<String, String>> _translationsCache = {};
  final Map<String, Map<String, dynamic>> _knowledgeCache = {};
  final Map<String, List<AtlasRoad>> _roadsCache = {};

  String _resolvePath(String relativePath) {
    if (relativePath.startsWith('packages/')) {
      return relativePath;
    }
    if (packageName == null || packageName!.isEmpty) {
      return relativePath;
    }
    return 'packages/$packageName/$relativePath';
  }

  Future<String> _loadStringWithFallback(String relativePath) async {
    final primary = _resolvePath(relativePath);
    try {
      return await _bundle.loadString(primary);
    } catch (_) {
      final stripped = primary.replaceFirst('packages/$packageName/', '');
      return _bundle.loadString(stripped);
    }
  }

  Future<ByteData> _loadBytesWithFallback(String assetPath) async {
    try {
      return await _bundle.load(assetPath);
    } catch (_) {
      final stripped = packageName != null
          ? assetPath.replaceFirst('packages/$packageName/', '')
          : assetPath;
      return _bundle.load(stripped);
    }
  }

  Future<ui.Image> _decodeAssetImage(
    String assetPath, {
    int? targetWidth,
  }) async {
    final bytes = await _loadBytesWithFallback(assetPath);
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(),
      targetWidth: targetWidth,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  }

  @override
  Future<List<AtlasBasemap>> loadBasemaps() async {
    if (_basemapsCache != null) return _basemapsCache!;
    final raw = await _loadStringWithFallback('assets/data/basemaps.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final list = (map['basemaps'] as List<dynamic>)
        .map((e) => AtlasBasemap.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    _basemapsCache = list;
    return list;
  }

  @override
  Future<ui.Image> loadBasemapImage(AtlasBasemap basemap) {
    return _decodeAssetImage(basemap.assetPath);
  }

  @override
  Future<ui.Image?> loadLandMaskImage(
    AtlasBasemap basemap, {
    int? targetWidth,
  }) async {
    final path = basemap.landMaskAssetPath;
    if (path == null || path.isEmpty) return null;
    try {
      return await _decodeAssetImage(path, targetWidth: targetWidth);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ui.Image?> loadBasemapTile(
    AtlasBasemap basemap,
    int col,
    int row, {
    int? targetWidth,
  }) async {
    if (!basemap.hasTiles) return null;
    final path = basemap.tileAssetPath(col, row);
    try {
      return await _decodeAssetImage(path, targetWidth: targetWidth);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<ui.Image?> loadDetailTile(
    AtlasDetailTileLayer layer,
    int col,
    int row, {
    int? targetWidth,
  }) async {
    final path = layer.tileAssetPath(col, row);
    try {
      return await _decodeAssetImage(path, targetWidth: targetWidth);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<List<AtlasPlace>> loadPlaces() async {
    if (_placesCache != null) return _placesCache!;
    final raw = await _loadStringWithFallback('assets/data/places.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;

    // Hydrate deduplicated multi-photo lists from place_photos.json
    final photosByPlace = await _loadPlacePhotosMap();

    final list = (map['places'] as List<dynamic>).map((e) {
      final place = AtlasPlace.fromJson(e as Map<String, dynamic>);
      final extraPhotos = photosByPlace[place.id];
      if (extraPhotos != null && extraPhotos.isNotEmpty) {
        return place.copyWith(photos: extraPhotos);
      }
      return place;
    }).toList(growable: false);

    _placesCache = list;
    return list;
  }

  Future<Map<String, List<AtlasPlacePhoto>>> _loadPlacePhotosMap() async {
    try {
      final raw = await _loadStringWithFallback('assets/data/place_photos.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final imagesRaw = map['images'] as Map<String, dynamic>? ?? const {};
      final byPlaceRaw = map['byPlace'] as Map<String, dynamic>? ?? const {};

      final result = <String, List<AtlasPlacePhoto>>{};
      for (final entry in byPlaceRaw.entries) {
        final items = entry.value as List<dynamic>;
        final photos = <AtlasPlacePhoto>[];
        for (final item in items) {
          final pair = item as List<dynamic>;
          final imgId = pair[0] as String;
          final desc = pair.length > 1 ? (pair[1] as String? ?? '') : '';
          final img = imagesRaw[imgId] as Map<String, dynamic>?;
          if (img == null) continue;
          photos.add(
            AtlasPlacePhoto(
              url: img['url'] as String,
              credit: img['credit'] as String? ?? 'Wikimedia Commons',
              license: img['license'] as String? ?? '',
              description: desc,
            ),
          );
        }
        if (photos.isNotEmpty) {
          result[entry.key] = List.unmodifiable(photos);
        }
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<Map<String, String>> loadPlaceTranslations(ui.Locale locale) async {
    final lang = locale.languageCode.toLowerCase();
    if (lang != 'pt') return const {};
    final cached = _translationsCache[lang];
    if (cached != null) return cached;
    try {
      final raw = await _loadStringWithFallback('assets/data/l10n_$lang.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final placesMap = (map['places'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v as String),
          ) ??
          const <String, String>{};
      _translationsCache[lang] = placesMap;
      return placesMap;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<Map<String, Map<String, Map<String, List<String>>>>>
      loadVerseIndex() async {
    if (_verseIndexCache != null) return _verseIndexCache!;
    try {
      final raw = await _loadStringWithFallback('assets/data/verse_index.json');
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final booksRaw = map['books'] as Map<String, dynamic>? ?? const {};
      final parsed = <String, Map<String, Map<String, List<String>>>>{};
      for (final bookEntry in booksRaw.entries) {
        final chRaw = bookEntry.value as Map<String, dynamic>;
        final chMap = <String, Map<String, List<String>>>{};
        for (final chEntry in chRaw.entries) {
          final vsRaw = chEntry.value as Map<String, dynamic>;
          final vsMap = <String, List<String>>{};
          for (final vsEntry in vsRaw.entries) {
            vsMap[vsEntry.key] = (vsEntry.value as List<dynamic>).cast<String>();
          }
          chMap[chEntry.key] = vsMap;
        }
        parsed[bookEntry.key] = chMap;
      }
      _verseIndexCache = parsed;
      return parsed;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<List<AtlasRiver>> loadRivers() async {
    if (_riversCache != null) return _riversCache!;
    final raw = await _loadStringWithFallback('assets/data/rivers.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final list = (map['rivers'] as List<dynamic>)
        .map((e) => AtlasRiver.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    _riversCache = list;
    return list;
  }

  @override
  Future<List<AtlasRoad>> loadRoads({required String basemapId}) async {
    final cached = _roadsCache[basemapId];
    if (cached != null) return cached;
    final raw = await _loadStringWithFallback('assets/data/roads_world.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final list = (map['roads'] as List<dynamic>)
        .map((e) => AtlasRoad.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    _roadsCache[basemapId] = list;
    return list;
  }

  @override
  Future<List<AtlasEra>> loadEras() async {
    if (_erasCache != null) return _erasCache!;
    final raw = await _loadStringWithFallback('assets/data/eras.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final list = (map['eras'] as List<dynamic>)
        .map((e) => AtlasEra.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    _erasCache = list;
    return list;
  }

  @override
  Future<List<AtlasJourney>> loadJourneys() async {
    if (_journeysCache != null) return _journeysCache!;
    final raw = await _loadStringWithFallback('assets/data/journeys.json');
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final list = (map['journeys'] as List<dynamic>)
        .map((e) => AtlasJourney.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    _journeysCache = list;
    return list;
  }

  Future<Map<String, dynamic>> _loadKnowledgeMap(ui.Locale? locale) async {
    final lang = locale?.languageCode.toLowerCase() == 'pt' ? 'pt' : 'en';
    final cached = _knowledgeCache[lang];
    if (cached != null) return cached;
    try {
      final raw = await _loadStringWithFallback(
        'assets/data/place_knowledge_$lang.json',
      );
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final placesMap = map['places'] as Map<String, dynamic>? ?? const {};
      _knowledgeCache[lang] = placesMap;
      return placesMap;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<AtlasPlaceDetail?> loadPlaceDetail(
    AtlasPlace place, {
    ui.Locale? locale,
  }) async {
    final knowledge = await _loadKnowledgeMap(locale);
    final entry = knowledge[place.id] as Map<String, dynamic>?;

    final events = (entry?['events'] as List<dynamic>?)
            ?.map((e) => AtlasPlaceEvent.fromJson(e as Map<String, dynamic>))
            .toList(growable: false) ??
        const <AtlasPlaceEvent>[];

    final pleiadesRaw = entry?['pleiadesUrl'] as String?;

    return AtlasPlaceDetail(
      place: place,
      description: entry?['summary'] as String?,
      events: events,
      peopleBorn:
          (entry?['peopleBorn'] as List<dynamic>?)?.cast<String>() ?? const [],
      peopleDied:
          (entry?['peopleDied'] as List<dynamic>?)?.cast<String>() ?? const [],
      peopleVisited:
          (entry?['peopleVisited'] as List<dynamic>?)?.cast<String>() ??
              const [],
      booksWritten:
          (entry?['booksWritten'] as List<dynamic>?)?.cast<String>() ??
              const [],
      ancientNames:
          (entry?['ancientNames'] as List<dynamic>?)?.cast<String>() ??
              const [],
      pleiadesUrl: pleiadesRaw != null && pleiadesRaw.isNotEmpty
          ? Uri.tryParse(pleiadesRaw)
          : null,
      verseExcerpts: place.verses
          .map((ref) => AtlasVerseExcerpt(reference: ref, text: ''))
          .toList(growable: false),
    );
  }
}

/// Convenience base class for host apps that want to wrap [AssetAtlasDataSource]
/// and override only specific methods (e.g., localized names or verse lookup).
class DelegatingAtlasDataSource implements AtlasDataSource {
  DelegatingAtlasDataSource(this.delegate);

  final AtlasDataSource delegate;

  @override
  Future<List<AtlasBasemap>> loadBasemaps() => delegate.loadBasemaps();

  @override
  Future<ui.Image> loadBasemapImage(AtlasBasemap basemap) =>
      delegate.loadBasemapImage(basemap);

  @override
  Future<ui.Image?> loadLandMaskImage(
    AtlasBasemap basemap, {
    int? targetWidth,
  }) =>
      delegate.loadLandMaskImage(basemap, targetWidth: targetWidth);

  @override
  Future<ui.Image?> loadBasemapTile(
    AtlasBasemap basemap,
    int col,
    int row, {
    int? targetWidth,
  }) =>
      delegate.loadBasemapTile(basemap, col, row, targetWidth: targetWidth);

  @override
  Future<ui.Image?> loadDetailTile(
    AtlasDetailTileLayer layer,
    int col,
    int row, {
    int? targetWidth,
  }) =>
      delegate.loadDetailTile(layer, col, row, targetWidth: targetWidth);

  @override
  Future<List<AtlasPlace>> loadPlaces() => delegate.loadPlaces();

  @override
  Future<Map<String, String>> loadPlaceTranslations(ui.Locale locale) =>
      delegate.loadPlaceTranslations(locale);

  @override
  Future<Map<String, Map<String, Map<String, List<String>>>>>
      loadVerseIndex() => delegate.loadVerseIndex();

  @override
  Future<List<AtlasRiver>> loadRivers() => delegate.loadRivers();

  @override
  Future<List<AtlasRoad>> loadRoads({required String basemapId}) =>
      delegate.loadRoads(basemapId: basemapId);

  @override
  Future<List<AtlasEra>> loadEras() => delegate.loadEras();

  @override
  Future<List<AtlasJourney>> loadJourneys() => delegate.loadJourneys();

  @override
  Future<AtlasPlaceDetail?> loadPlaceDetail(
    AtlasPlace place, {
    ui.Locale? locale,
  }) =>
      delegate.loadPlaceDetail(place, locale: locale);
}

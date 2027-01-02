import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/atlas_models.dart';

/// Top-level JSON parser for `roads_world.json` (1+ MB) so `compute()` can
/// decode it in a background isolate on Mobile/Desktop without janking the UI.
List<AtlasRoad> _parseRoadsJson(String raw) {
  final map = jsonDecode(raw) as Map<String, dynamic>;
  return (map['roads'] as List<dynamic>)
      .map((e) => AtlasRoad.fromJson(e as Map<String, dynamic>))
      .toList(growable: false);
}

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
  Future<Map<String, AtlasPerson>> loadPeople();
  Future<AtlasLocaleBundle> loadLocaleBundle(ui.Locale locale);
  Future<Map<String, String>> loadPlaceTranslations(ui.Locale locale);
  /// Full untruncated verse index keyed by USFM book -> chapter -> verse -> placeIds.
  Future<Map<String, Map<String, Map<String, List<String>>>>> loadVerseIndex();
  Future<List<AtlasRiver>> loadRivers();
  Future<List<AtlasRoad>> loadRoads({required String basemapId});
  Future<List<AtlasEra>> loadEras();
  Future<List<AtlasJourney>> loadJourneys();
  Future<List<AtlasTimelineEvent>> loadTimelineEvents();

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
  Map<String, List<AtlasPlacePhoto>>? _placePhotosCache;
  Map<String, List<AtlasBattle>>? _battlesByPlaceCache;
  Map<String, List<AtlasAncientSource>>? _ancientSourcesCache;
  Map<String, AtlasPerson>? _peopleCache;
  Map<String, Map<String, Map<String, List<String>>>>? _verseIndexCache;
  List<AtlasRiver>? _riversCache;
  List<AtlasEra>? _erasCache;
  List<AtlasJourney>? _journeysCache;
  List<AtlasTimelineEvent>? _timelineEventsCache;
  final Map<String, AtlasLocaleBundle> _localeBundleCache = {};
  Map<String, dynamic>? _baseKnowledgeCache;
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

    final list = (map['places'] as List<dynamic>)
        .map((e) => AtlasPlace.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);

    _placesCache = list;
    return list;
  }

  Future<Map<String, List<AtlasPlacePhoto>>> _loadPlacePhotosMap() async {
    if (_placePhotosCache != null) return _placePhotosCache!;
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
      _placePhotosCache = result;
      return result;
    } catch (_) {
      return const {};
    }
  }

  Future<Map<String, dynamic>?> _tryLoadJson(String relativePath) async {
    try {
      final raw = await _loadStringWithFallback(relativePath);
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, AtlasPerson>> loadPeople() async {
    if (_peopleCache != null) return _peopleCache!;
    final map = await _tryLoadJson('assets/data/people.json');
    final raw = map?['people'] as Map<String, dynamic>? ?? const {};
    final parsed = <String, AtlasPerson>{
      for (final e in raw.entries)
        if (e.value is Map<String, dynamic>)
          e.key: AtlasPerson.fromJson(e.value as Map<String, dynamic>),
    };
    _peopleCache = parsed;
    return parsed;
  }

  @override
  Future<AtlasLocaleBundle> loadLocaleBundle(ui.Locale locale) async {
    final lang = locale.languageCode.toLowerCase();
    final country = locale.countryCode?.toLowerCase();
    final cacheKey = (country != null && country.isNotEmpty)
        ? '${lang}_$country'
        : lang;

    final cached = _localeBundleCache[cacheKey];
    if (cached != null) return cached;

    if (lang == 'en') {
      const empty = AtlasLocaleBundle.empty('en');
      _localeBundleCache[cacheKey] = empty;
      return empty;
    }

    // Fallback chain: <lang>_<country> -> <lang> -> empty (English base).
    final candidates = <String>[
      if (country != null && country.isNotEmpty) '${lang}_$country',
      lang,
    ];

    for (final code in candidates) {
      final base = 'assets/data/l10n/$code';
      final files = await Future.wait([
        _tryLoadJson('$base/places.json'),
        _tryLoadJson('$base/knowledge.json'),
        _tryLoadJson('$base/eras.json'),
        _tryLoadJson('$base/journeys.json'),
        _tryLoadJson('$base/rivers.json'),
        _tryLoadJson('$base/basemaps.json'),
        _tryLoadJson('$base/people.json'),
        _tryLoadJson('$base/battles.json'),
        _tryLoadJson('$base/ancient_sources.json'),
        _tryLoadJson('$base/timeline_events.json'),
      ]);

      if (files.every((f) => f == null)) continue;

      final placesMap = (files[0]?['places'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v.toString()),
          ) ??
          const <String, String>{};

      final knowledge = files[1] != null
          ? AtlasKnowledgeL10n.fromJson(files[1]!)
          : const AtlasKnowledgeL10n.empty();

      final erasRaw = files[2]?['eras'] as Map<String, dynamic>? ?? const {};
      final erasMap = <String, AtlasEraL10n>{
        for (final e in erasRaw.entries)
          if (e.value is Map<String, dynamic>)
            e.key: AtlasEraL10n.fromJson(e.value as Map<String, dynamic>),
      };

      final journeysRaw =
          files[3]?['journeys'] as Map<String, dynamic>? ?? const {};
      final journeysMap = <String, AtlasJourneyL10n>{
        for (final e in journeysRaw.entries)
          if (e.value is Map<String, dynamic>)
            e.key: AtlasJourneyL10n.fromJson(e.value as Map<String, dynamic>),
      };

      final riversMap = (files[4]?['rivers'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v.toString()),
          ) ??
          const <String, String>{};

      final basemapsMap = (files[5]?['basemaps'] as Map<String, dynamic>?)?.map(
            (k, v) => MapEntry(k, v.toString()),
          ) ??
          const <String, String>{};

      final peopleRaw =
          files[6]?['people'] as Map<String, dynamic>? ?? const {};
      final peopleMap = <String, AtlasPersonL10n>{
        for (final e in peopleRaw.entries)
          if (e.value is Map<String, dynamic>)
            e.key: AtlasPersonL10n.fromJson(e.value as Map<String, dynamic>),
      };

      final battlesRaw =
          files[7]?['battles'] as Map<String, dynamic>? ?? const {};
      final battlesMap = <String, AtlasBattleL10n>{
        for (final e in battlesRaw.entries)
          if (e.value is Map<String, dynamic>)
            e.key: AtlasBattleL10n.fromJson(e.value as Map<String, dynamic>),
      };

      final ancientRaw =
          files[8]?['places'] as Map<String, dynamic>? ?? const {};
      final ancientMap = <String, List<AtlasAncientSource>>{
        for (final e in ancientRaw.entries)
          if (e.value is List<dynamic>)
            e.key: (e.value as List<dynamic>)
                .whereType<Map<String, dynamic>>()
                .map(AtlasAncientSource.fromJson)
                .toList(growable: false),
      };

      final timelineEventsMap =
          (files[9]?['events'] as Map<String, dynamic>?)?.map(
                (k, v) => MapEntry(k, v.toString()),
              ) ??
              const <String, String>{};

      final bundle = AtlasLocaleBundle(
        languageCode: code,
        places: placesMap,
        knowledge: knowledge,
        people: peopleMap,
        battles: battlesMap,
        ancientSources: ancientMap,
        timelineEvents: timelineEventsMap,
        eras: erasMap,
        journeys: journeysMap,
        rivers: riversMap,
        basemaps: basemapsMap,
      );
      _localeBundleCache[cacheKey] = bundle;
      return bundle;
    }

    final empty = AtlasLocaleBundle.empty(lang);
    _localeBundleCache[cacheKey] = empty;
    return empty;
  }

  @override
  Future<Map<String, String>> loadPlaceTranslations(ui.Locale locale) async {
    final bundle = await loadLocaleBundle(locale);
    return bundle.places;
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
    final list = await compute(_parseRoadsJson, raw);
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

  @override
  Future<List<AtlasTimelineEvent>> loadTimelineEvents() async {
    if (_timelineEventsCache != null) return _timelineEventsCache!;
    final map = await _tryLoadJson('assets/data/timeline_events.json');
    final raw = map?['events'] as List<dynamic>? ?? const [];
    final list = raw
        .whereType<Map<String, dynamic>>()
        .map(AtlasTimelineEvent.fromJson)
        .toList(growable: false);
    _timelineEventsCache = list;
    return list;
  }

  Future<Map<String, dynamic>> _loadBaseKnowledgeMap() async {
    if (_baseKnowledgeCache != null) return _baseKnowledgeCache!;
    final map = await _tryLoadJson('assets/data/place_knowledge_en.json');
    final placesMap = map?['places'] as Map<String, dynamic>? ?? const {};
    _baseKnowledgeCache = placesMap;
    return placesMap;
  }

  Future<Map<String, List<AtlasBattle>>> _loadBattlesByPlaceMap() async {
    if (_battlesByPlaceCache != null) return _battlesByPlaceCache!;
    final map = await _tryLoadJson('assets/data/battles.json');
    final raw = map?['battles'] as List<dynamic>? ?? const [];
    final grouped = <String, List<AtlasBattle>>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final battle = AtlasBattle.fromJson(item);
      if (battle.placeId.isEmpty) continue;
      grouped.putIfAbsent(battle.placeId, () => []).add(battle);
    }
    _battlesByPlaceCache = grouped;
    return grouped;
  }

  Future<Map<String, List<AtlasAncientSource>>> _loadAncientSourcesMap() async {
    if (_ancientSourcesCache != null) return _ancientSourcesCache!;
    final map = await _tryLoadJson('assets/data/ancient_sources.json');
    final raw = map?['places'] as Map<String, dynamic>? ?? const {};
    final parsed = <String, List<AtlasAncientSource>>{
      for (final e in raw.entries)
        if (e.value is List<dynamic>)
          e.key: (e.value as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .map(AtlasAncientSource.fromJson)
              .toList(growable: false),
    };
    _ancientSourcesCache = parsed;
    return parsed;
  }

  @override
  Future<AtlasPlaceDetail?> loadPlaceDetail(
    AtlasPlace place, {
    ui.Locale? locale,
  }) async {
    final fetched = await Future.wait<Object?>([
      _loadBaseKnowledgeMap(),
      loadPeople(),
      _loadPlacePhotosMap(),
      _loadBattlesByPlaceMap(),
      _loadAncientSourcesMap(),
      locale != null
          ? loadLocaleBundle(locale)
          : Future<AtlasLocaleBundle>.value(const AtlasLocaleBundle.empty()),
    ]);
    final baseKnowledge = fetched[0] as Map<String, dynamic>;
    final peopleMap = fetched[1] as Map<String, AtlasPerson>;
    final photosByPlace = fetched[2] as Map<String, List<AtlasPlacePhoto>>;
    final battlesByPlace = fetched[3] as Map<String, List<AtlasBattle>>;
    final ancientByPlace = fetched[4] as Map<String, List<AtlasAncientSource>>;
    final bundle = fetched[5] as AtlasLocaleBundle;
    final entry = baseKnowledge[place.id] as Map<String, dynamic>?;
    final l10n = bundle.knowledge;

    final rawBattles = battlesByPlace[place.id] ?? const <AtlasBattle>[];
    final localizedBattles = rawBattles.map((b) {
      final ov = bundle.battles[b.id];
      if (ov == null) return b;
      return AtlasBattle(
        id: b.id,
        placeId: b.placeId,
        title: ov.title ?? b.title,
        year: b.year,
        sides: ov.sides ?? b.sides,
        outcome: ov.outcome ?? b.outcome,
        ref: b.ref,
      );
    }).toList(growable: false);

    final baseAncient = ancientByPlace[place.id] ?? const <AtlasAncientSource>[];
    final locAncient = bundle.ancientSources[place.id];
    final localizedAncient = <AtlasAncientSource>[
      for (var i = 0; i < baseAncient.length; i++)
        if (locAncient != null && i < locAncient.length)
          AtlasAncientSource(
            author: locAncient[i].author.isNotEmpty
                ? locAncient[i].author
                : baseAncient[i].author,
            work: locAncient[i].work.isNotEmpty
                ? locAncient[i].work
                : baseAncient[i].work,
            summary: locAncient[i].summary.isNotEmpty
                ? locAncient[i].summary
                : baseAncient[i].summary,
            passage: baseAncient[i].passage,
            url: baseAncient[i].url,
          )
        else
          baseAncient[i],
    ];

    final summary =
        l10n.summaries[place.id] ?? entry?['summary'] as String?;

    final events = (entry?['events'] as List<dynamic>?)
            ?.map((e) {
              final ev = AtlasPlaceEvent.fromJson(e as Map<String, dynamic>);
              final translated = l10n.events[ev.title];
              return translated != null && translated.isNotEmpty
                  ? AtlasPlaceEvent(title: translated, year: ev.year)
                  : ev;
            })
            .toList(growable: false) ??
        const <AtlasPlaceEvent>[];

    List<String> readIds(String key) {
      return (entry?[key] as List<dynamic>?)?.cast<String>() ?? const [];
    }

    List<String> resolvePersonNames(List<String> ids) {
      if (ids.isEmpty) return const [];
      return ids.map((id) {
        final localized = bundle.personName(id);
        if (localized != null && localized.isNotEmpty) return localized;
        return peopleMap[id]?.name ?? id;
      }).toList(growable: false);
    }

    List<String> mapList(String key, Map<String, String> overlay) {
      final raw = (entry?[key] as List<dynamic>?)?.cast<String>();
      if (raw == null || raw.isEmpty) return const [];
      if (overlay.isEmpty) return raw;
      return raw.map((item) => overlay[item] ?? item).toList(growable: false);
    }

    final bornIds = readIds('peopleBorn');
    final diedIds = readIds('peopleDied');
    final visitedIds = readIds('peopleVisited');
    final pleiadesRaw = entry?['pleiadesUrl'] as String?;

    return AtlasPlaceDetail(
      place: place,
      description: summary,
      events: events,
      battles: localizedBattles,
      ancientSources: localizedAncient,
      peopleBorn: resolvePersonNames(bornIds),
      peopleDied: resolvePersonNames(diedIds),
      peopleVisited: resolvePersonNames(visitedIds),
      peopleBornIds: bornIds,
      peopleDiedIds: diedIds,
      peopleVisitedIds: visitedIds,
      booksWritten: mapList('booksWritten', l10n.books),
      ancientNames:
          (entry?['ancientNames'] as List<dynamic>?)?.cast<String>() ??
              const [],
      photos: photosByPlace[place.id] ?? place.photos,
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
  Future<Map<String, AtlasPerson>> loadPeople() => delegate.loadPeople();

  @override
  Future<AtlasLocaleBundle> loadLocaleBundle(ui.Locale locale) =>
      delegate.loadLocaleBundle(locale);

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
  Future<List<AtlasTimelineEvent>> loadTimelineEvents() =>
      delegate.loadTimelineEvents();

  @override
  Future<AtlasPlaceDetail?> loadPlaceDetail(
    AtlasPlace place, {
    ui.Locale? locale,
  }) =>
      delegate.loadPlaceDetail(place, locale: locale);
}

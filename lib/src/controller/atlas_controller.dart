import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../data/atlas_data_source.dart';
import '../geo/atlas_projection.dart';
import '../geo/scripture_ref.dart';
import '../l10n/atlas_strings.dart';
import '../models/atlas_models.dart';
import '../models/geo.dart';

/// Camera state snapshot used for smooth fly-to animations.
@immutable
class AtlasCameraState {
  const AtlasCameraState({
    required this.center,
    required this.scale,
    required this.rotation,
  });

  /// Center point in basemap pixel space (`0..15360`, `0..9728`).
  final Offset center;

  /// Zoom scale (screen pixels per basemap pixel).
  final double scale;

  /// Clockwise rotation in radians (0 = North up).
  final double rotation;

  static AtlasCameraState lerp(
    AtlasCameraState a,
    AtlasCameraState b,
    double t,
  ) {
    return AtlasCameraState(
      center: Offset.lerp(a.center, b.center, t)!,
      scale: ui.lerpDouble(a.scale, b.scale, t)!,
      rotation: ui.lerpDouble(a.rotation, b.rotation, t)!,
    );
  }
}

/// Screen-space hit target recorded by [AtlasMapPainter] for a place that was
/// actually rendered on screen in the current frame.
@immutable
class AtlasRenderedHitTarget {
  const AtlasRenderedHitTarget({
    required this.place,
    required this.markerPos,
    this.labelRect,
  });

  final AtlasPlace place;
  final Offset markerPos;
  final Rect? labelRect;
}

/// Callback invoked when the controller requests an animated camera transition.
typedef AtlasCameraAnimateCallback = void Function(
  AtlasCameraState from,
  AtlasCameraState to,
  Duration duration,
);

/// Manages map data, tiled high-resolution SRTM basemap loading, 2D camera
/// transform (pan/zoom/rotate), localization (`Locale`), 14-era timeline,
/// era-filtered Roman roads, journey synchronization, and distance measurement.
class AtlasController extends ChangeNotifier {
  AtlasController({
    AtlasDataSource? dataSource,
    this.initialBasemapId = 'biblical_world',
    Locale locale = const Locale('en'),
    Map<String, String>? bookNames,
    String Function(AtlasScriptureRef ref)? scriptureReferenceFormatter,
    this.minScaleFactor = 0.85,
    this.maxScale = 14.0,
    this.maxCachedLevel1Tiles = 16,
    this.maxCachedLevel2Tiles = 12,
  })  : dataSource = dataSource ?? AssetAtlasDataSource(),
        _locale = locale,
        _bookNames = bookNames,
        _scriptureReferenceFormatter = scriptureReferenceFormatter;

  final AtlasDataSource dataSource;
  final String initialBasemapId;
  final double minScaleFactor;
  final double maxScale;
  final int maxCachedLevel1Tiles;
  final int maxCachedLevel2Tiles;

  /// Scale threshold above which Level-1 high-res tiles are decoded & drawn.
  static const double level1MinScale = 0.24;

  bool _disposed = false;
  bool _isLoadingLandMask = false;

  @override
  void dispose() {
    _disposed = true;
    _disposeAllTileCaches();
    _disposeLandMask();
    _basemapImage?.dispose();
    _basemapImage = null;
    super.dispose();
  }

  void _disposeAllTileCaches() {
    for (final img in _loadedTiles.values) {
      img.dispose();
    }
    _loadedTiles.clear();
    _loadingTiles.clear();
    for (final img in _loadedDetailTiles.values) {
      img.dispose();
    }
    _loadedDetailTiles.clear();
    _loadingDetailTiles.clear();
  }

  void _disposeLevel1Tiles() {
    if (_loadedTiles.isEmpty) return;
    for (final img in _loadedTiles.values) {
      img.dispose();
    }
    _loadedTiles.clear();
    _loadingTiles.clear();
  }

  void _disposeLevel2Tiles() {
    if (_loadedDetailTiles.isEmpty) return;
    for (final img in _loadedDetailTiles.values) {
      img.dispose();
    }
    _loadedDetailTiles.clear();
    _loadingDetailTiles.clear();
  }

  void _disposeLandMask() {
    _landMaskImage?.dispose();
    _landMaskImage = null;
    _isLoadingLandMask = false;
  }

  void _ensureLandMaskLoaded() {
    final bm = _activeBasemap;
    if (bm == null || _landMaskImage != null || _isLoadingLandMask) return;
    _isLoadingLandMask = true;
    // Decode coastal mask at 2048px width (~10.6 MB instead of 42.5 MB)
    dataSource.loadLandMaskImage(bm, targetWidth: 2048).then((img) {
      _isLoadingLandMask = false;
      if (_disposed || _activeEra == null || _activeBasemap?.id != bm.id) {
        img?.dispose();
        return;
      }
      _landMaskImage = img;
      _safeNotify();
    });
  }

  void _evictLru(
    Map<String, ui.Image> cache,
    Set<String> visibleKeys,
    int maxEntries,
  ) {
    if (cache.length <= maxEntries) return;
    final keysToRemove = <String>[];
    for (final key in cache.keys) {
      if (cache.length - keysToRemove.length <= maxEntries) break;
      if (!visibleKeys.contains(key)) {
        keysToRemove.add(key);
      }
    }
    for (final key in keysToRemove) {
      cache.remove(key)?.dispose();
    }
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  // --- Localization ---
  Locale _locale;
  AtlasLocaleBundle _localeBundle = const AtlasLocaleBundle.empty();
  Map<String, String>? _bookNames;
  String Function(AtlasScriptureRef ref)? _scriptureReferenceFormatter;

  // --- Data state ---
  bool _isLoading = true;
  Object? _error;
  List<AtlasBasemap> _basemaps = const [];
  AtlasBasemap? _activeBasemap;
  ui.Image? _basemapImage;
  ui.Image? _landMaskImage;
  final Map<String, ui.Image> _loadedTiles = {};
  final Set<String> _loadingTiles = {};
  final Map<String, ui.Image> _loadedDetailTiles = {};
  final Set<String> _loadingDetailTiles = {};
  AtlasProjection? _projection;

  List<AtlasPlace> _places = const [];
  Map<String, AtlasPlace> _placesById = const {};
  Map<String, AtlasPerson> _peopleById = const {};
  Map<String, Map<String, Map<String, List<String>>>> _verseIndex = const {};
  List<AtlasRiver> _rivers = const [];
  List<AtlasRoad> _roads = const [];
  bool _isLoadingRoads = false;
  List<AtlasEra> _eras = const [];
  List<AtlasJourney> _journeys = const [];
  List<AtlasTimelineEvent> _timelineEvents = const [];

  // --- Camera state ---
  Size _viewportSize = Size.zero;
  AtlasCameraState _camera = const AtlasCameraState(
    center: Offset.zero,
    scale: 1.0,
    rotation: 0.0,
  );
  AtlasCameraAnimateCallback? onAnimateCamera;

  // --- Layers, timeline & filters ---
  bool _showPlaces = true;
  bool _showRivers = true;
  bool _showRoads = false;
  AtlasEra? _activeEra;
  int? _activeYear;
  AtlasJourney? _activeJourney;
  AtlasScriptureRef? _activeReference;
  Set<String> _activeReferencePlaceIds = const {};
  AtlasPerson? _activePersonFilter;
  Set<String> _activePersonPlaceIds = const {};
  String? _bookFilter;
  String _searchQuery = '';
  AtlasPlace? _selectedPlace;
  AtlasPlaceDetail? _selectedPlaceDetail;
  bool _isLoadingPlaceDetail = false;

  // --- Distance measurement ---
  bool _measureMode = false;
  final List<GeoPoint> _measurePoints = [];

  // --- Rendered hit targets (populated silently by AtlasMapPainter.paint) ---
  List<AtlasRenderedHitTarget> _renderedHitTargets = const [];

  void setRenderedHitTargets(List<AtlasRenderedHitTarget> targets) {
    _renderedHitTargets = targets;
  }

  // --- Getters ---
  Locale get locale => _locale;
  AtlasStrings get strings => AtlasStrings.of(_locale);

  bool get isLoading => _isLoading;
  Object? get error => _error;
  List<AtlasBasemap> get basemaps => _basemaps;
  AtlasBasemap? get activeBasemap => _activeBasemap;
  ui.Image? get basemapImage => _basemapImage;
  ui.Image? get landMaskImage => _landMaskImage;
  Map<String, ui.Image> get loadedTiles => _loadedTiles;
  Map<String, ui.Image> get loadedDetailTiles => _loadedDetailTiles;
  AtlasProjection? get projection => _projection;

  List<AtlasPlace> get allPlaces => _places;
  List<AtlasRiver> get rivers => _rivers;
  List<AtlasRoad> get roads => _roads;
  bool get isLoadingRoads => _isLoadingRoads;
  List<AtlasEra> get eras => _eras;
  List<AtlasJourney> get journeys => _journeys;
  List<AtlasTimelineEvent> get timelineEvents => _timelineEvents;

  String timelineEventTitle(AtlasTimelineEvent ev) =>
      _localeBundle.timelineEvents[ev.id] ?? ev.title;

  /// Returns the closest dated [AtlasTimelineEvent] near [year] (within [maxDiff] years).
  AtlasTimelineEvent? nearestTimelineEvent(int year, {int maxDiff = 35}) {
    AtlasTimelineEvent? best;
    var bestDiff = maxDiff + 1;
    for (final ev in _timelineEvents) {
      final d = (ev.year - year).abs();
      if (d < bestDiff) {
        bestDiff = d;
        best = ev;
      }
    }
    return best;
  }

  /// Finds the historical [AtlasEra] containing [year] (or closest to it).
  AtlasEra? eraForYear(int year) {
    if (_eras.isEmpty) return null;
    for (final e in _eras) {
      if (year >= e.yearStart && year <= e.yearEnd) return e;
    }
    AtlasEra best = _eras.first;
    var bestDist = ((best.yearStart + best.yearEnd) / 2 - year).abs();
    for (final e in _eras.skip(1)) {
      final d = ((e.yearStart + e.yearEnd) / 2 - year).abs();
      if (d < bestDist) {
        bestDist = d;
        best = e;
      }
    }
    return best;
  }

  /// Steps forward (+1) or backward (-1) across [eras].
  void stepEra(int delta) {
    if (_eras.isEmpty) return;
    if (_activeEra == null) {
      setActiveEra(delta >= 0 ? _eras.first : _eras.last);
      return;
    }
    final idx = _eras.indexWhere((e) => e.id == _activeEra!.id);
    final nextIdx = (idx + delta).clamp(0, _eras.length - 1);
    setActiveEra(_eras[nextIdx]);
  }

  Size get viewportSize => _viewportSize;
  AtlasCameraState get camera => _camera;
  double get scale => _camera.scale;
  double get rotation => _camera.rotation;
  bool get isRotated => _camera.rotation.abs() > 0.02;

  bool get showPlaces => _showPlaces;
  bool get showRivers => _showRivers;
  bool get showRoads => _showRoads;

  /// True when either no era is selected ("Show all") or the active era is
  /// from 63 BC onward (Roman era).
  bool get roadsAvailableForActiveEra =>
      _activeEra == null || _activeEra!.hasRomanRoads;

  /// Whether Roman roads should be rendered on the canvas right now.
  bool get shouldRenderRoads => _showRoads && roadsAvailableForActiveEra;

  AtlasEra? get activeEra => _activeEra;
  int? get activeYear => _activeYear;
  AtlasJourney? get activeJourney => _activeJourney;
  AtlasScriptureRef? get activeReference => _activeReference;
  Set<String> get activeReferencePlaceIds => _activeReferencePlaceIds;
  AtlasPerson? get activePersonFilter => _activePersonFilter;
  Set<String> get activePersonPlaceIds => _activePersonPlaceIds;
  Set<String> get activeJourneyPlaceIds =>
      _activeJourney?.stops.map((s) => s.placeId).toSet() ?? const {};
  String? get bookFilter => _bookFilter;
  String get searchQuery => _searchQuery;
  AtlasPlace? get selectedPlace => _selectedPlace;
  AtlasPlaceDetail? get selectedPlaceDetail => _selectedPlaceDetail;
  bool get isLoadingPlaceDetail => _isLoadingPlaceDetail;

  bool get measureMode => _measureMode;
  List<GeoPoint> get measurePoints => List.unmodifiable(_measurePoints);
  double get measureDistanceKm => polylineDistanceKm(_measurePoints);

  /// Normalized `[0.0, 1.0]` position along the 14-segment era timeline,
  /// or `null` when "Show all" is active.
  double? get timelinePosition {
    final era = _activeEra;
    if (era == null || _eras.isEmpty) return null;
    final idx = _eras.indexWhere((e) => e.id == era.id);
    if (idx < 0) return null;
    final span = math.max(1, era.yearEnd - era.yearStart);
    final yr = (_activeYear ?? ((era.yearStart + era.yearEnd) ~/ 2))
        .clamp(era.yearStart, era.yearEnd);
    final frac = (yr - era.yearStart) / span;
    return ((idx + frac) / _eras.length).clamp(0.0, 1.0);
  }

  static final RegExp _trailingDisambig = RegExp(r'\s+\d+$');

  /// Optional custom book names/abbreviations keyed by canonical 3-letter USFM code
  /// (https://ubsicap.github.io/usfm/identification/books.html).
  Map<String, String>? get bookNames => _bookNames;

  /// Updates the optional custom USFM book names map (e.g. `{'GEN': 'Gn'}`).
  void setBookNames(Map<String, String>? bookNames) {
    if (identical(_bookNames, bookNames)) return;
    _bookNames = bookNames;
    notifyListeners();
  }

  /// Updates the optional custom scripture reference formatter.
  void setScriptureReferenceFormatter(
    String Function(AtlasScriptureRef ref)? formatter,
  ) {
    if (_scriptureReferenceFormatter == formatter) return;
    _scriptureReferenceFormatter = formatter;
    notifyListeners();
  }

  /// Parses a USFM, OSIS, or localized scripture reference string using any
  /// custom [bookNames] configured on this controller.
  AtlasScriptureRef? parseReference(String input) =>
      AtlasScriptureRef.tryParse(input, bookNames: _bookNames);

  /// Formats a parsed [AtlasScriptureRef] for UI display using:
  /// 1. [scriptureReferenceFormatter] (if provided),
  /// 2. [bookNames] keyed by USFM 3-letter code (if provided),
  /// 3. Built-in locale abbreviations (`pt` -> `Gn`, `Jz`, `Rt`; `en` -> `Gen`, `Judg`, `Ruth`).
  String formatReference(AtlasScriptureRef ref) {
    final custom = _scriptureReferenceFormatter;
    if (custom != null) return custom(ref);
    return ref.format(
      bookNames: _bookNames,
      fallbackBookNames: AtlasScriptureRef.defaultBookNamesForLocale(_locale),
    );
  }

  /// Formats a raw scripture reference string (OSIS or USFM, e.g. `'Judg.17.7'`
  /// or `'JDG 17:7'`) for UI display.
  String formatReferenceString(String rawRef) {
    final parsed = parseReference(rawRef);
    if (parsed == null) return rawRef.replaceAll('.', ' ');
    return formatReference(parsed);
  }

  /// Active multi-language overlay bundle for [locale].
  AtlasLocaleBundle get localeBundle => _localeBundle;

  /// Localized display name for a place according to the active [locale],
  /// stripping technical OpenBible disambiguation numbers (e.g. `Gilead 1` -> `Gilead`).
  String placeName(AtlasPlace place) {
    final raw = _localeBundle.places[place.id] ?? place.name;
    return raw.replaceFirst(_trailingDisambig, '');
  }

  String eraName(AtlasEra era) =>
      _localeBundle.eraName(era.id) ?? era.localizedName(_locale);

  String eraDescription(AtlasEra era) =>
      _localeBundle.eraDescription(era.id) ?? era.localizedDescription(_locale);

  String eraPolygonLabel(AtlasEra era, AtlasEraPolygon poly) =>
      _localeBundle.eraPolygonLabel(era.id, poly.label) ??
      poly.localizedLabel(_locale);

  String journeyName(AtlasJourney journey) =>
      _localeBundle.journeyName(journey.id) ?? journey.localizedName(_locale);

  String journeyDescription(AtlasJourney journey) =>
      _localeBundle.journeyDescription(journey.id) ??
      journey.localizedDescription(_locale);

  String journeyStopName(
    AtlasJourney journey,
    int stopIndex,
    AtlasJourneyStop stop,
  ) =>
      _localeBundle.journeyStopName(journey.id, stopIndex) ??
      stop.localizedName(_locale);

  String journeyStopNote(
    AtlasJourney journey,
    int stopIndex,
    AtlasJourneyStop stop,
  ) =>
      _localeBundle.journeyStopNote(journey.id, stopIndex) ??
      stop.localizedNote(_locale);

  String riverName(AtlasRiver river) =>
      _localeBundle.riverName(river.name) ?? river.localizedName(_locale);

  Map<String, AtlasPerson> get peopleById => _peopleById;

  AtlasPerson? personById(String id) => _peopleById[id];

  AtlasPlace? placeById(String id) => _placesById[id];

  String personName(AtlasPerson person) =>
      _localeBundle.personName(person.id) ?? person.name;

  String? personSummary(AtlasPerson person) =>
      _localeBundle.personSummary(person.id) ?? person.summary;

  /// Minimum scale that fits the active basemap nicely inside the viewport.
  double get minScale {
    final bm = _activeBasemap;
    if (bm == null || _viewportSize.isEmpty) return 0.1;
    final sx = _viewportSize.width / bm.width;
    final sy = _viewportSize.height / bm.height;
    return math.max(sx, sy) * minScaleFactor;
  }

  /// Places filtered by active basemap bounds, active scripture reference
  /// (verse/chapter/book), active era chronological range, and search.
  List<AtlasPlace> get visiblePlaces {
    final bm = _activeBasemap;
    if (bm == null) return const [];
    final q = normalizeForSearch(_searchQuery);
    final era = _activeEra;
    final journeyIds = activeJourneyPlaceIds;
    final refFilter = _activeReference;

    return _places.where((p) {
      if (!bm.bounds.contains(p.location)) return false;

      if (refFilter != null) {
        if (!_activeReferencePlaceIds.contains(p.id)) return false;
      } else if (_activePersonFilter != null) {
        if (!_activePersonPlaceIds.contains(p.id)) return false;
      } else {
        final isJourneyStop = journeyIds.contains(p.id);
        if (!isJourneyStop) {
          if (_bookFilter != null && _bookFilter!.isNotEmpty) {
            if (!p.books.contains(_bookFilter)) return false;
          } else if (era != null) {
            if (!p.isActiveInEra(era)) return false;
          }
        }
      }

      if (q.isNotEmpty && parseReference(_searchQuery) == null) {
        final localized = normalizeForSearch(placeName(p));
        final orig = normalizeForSearch(p.name);
        final matchAlt =
            p.altNames.any((a) => normalizeForSearch(a).contains(q));
        final matchMod = normalizeForSearch(p.modernName ?? '').contains(q);
        if (!localized.contains(q) &&
            !orig.contains(q) &&
            !matchAlt &&
            !matchMod) {
          return false;
        }
      }
      return true;
    }).toList(growable: false);
  }

  /// Updates the active [Locale] and loads the language overlay bundle on demand.
  Future<void> setLocale(Locale locale) async {
    if (_locale.languageCode == locale.languageCode &&
        _locale.countryCode == locale.countryCode) {
      return;
    }
    _locale = locale;
    _localeBundle = await dataSource.loadLocaleBundle(locale);
    final selected = _selectedPlace;
    if (selected != null) {
      _selectedPlaceDetail =
          await dataSource.loadPlaceDetail(selected, locale: _locale);
    }
    notifyListeners();
  }

  /// Loads initial basemap, land mask, places, translations, rivers, eras, and journeys.
  Future<void> initialize() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      final results = await Future.wait([
        dataSource.loadBasemaps(),
        dataSource.loadPlaces(),
        dataSource.loadRivers(),
        dataSource.loadEras(),
        dataSource.loadJourneys(),
        dataSource.loadLocaleBundle(_locale),
        dataSource.loadVerseIndex(),
        dataSource.loadTimelineEvents(),
      ]);
      _basemaps = results[0] as List<AtlasBasemap>;
      _places = results[1] as List<AtlasPlace>;
      _placesById = {for (final p in _places) p.id: p};
      _rivers = results[2] as List<AtlasRiver>;
      _eras = results[3] as List<AtlasEra>;
      _journeys = results[4] as List<AtlasJourney>;
      _localeBundle = results[5] as AtlasLocaleBundle;
      _verseIndex =
          results[6] as Map<String, Map<String, Map<String, List<String>>>>;
      _timelineEvents = results[7] as List<AtlasTimelineEvent>;

      final initial = _basemaps.firstWhere(
        (b) => b.id == initialBasemapId,
        orElse: () => _basemaps.first,
      );
      await _activateBasemap(initial, notify: false);
      _isLoading = false;
      notifyListeners();
      _requestVisibleTiles();
    } catch (e) {
      _error = e;
      _isLoading = false;
      notifyListeners();
    }
  }

  void updateViewportSize(Size size) {
    if (size.isEmpty || size == _viewportSize) return;
    final wasEmpty = _viewportSize.isEmpty;
    _viewportSize = size;
    if (wasEmpty && _activeBasemap != null) {
      _resetCameraForBasemap(_activeBasemap!);
    } else {
      _camera = _clampCamera(_camera);
    }
    _requestVisibleTiles();
    notifyListeners();
  }

  Future<void> setBasemap(String basemapId) async {
    if (_activeBasemap?.id == basemapId) return;
    final target = _basemaps.where((b) => b.id == basemapId).firstOrNull;
    if (target == null) return;
    await _activateBasemap(target, notify: true);
  }

  Future<void> _activateBasemap(
    AtlasBasemap basemap, {
    required bool notify,
  }) async {
    final newImage = await dataSource.loadBasemapImage(basemap);
    if (_disposed) {
      newImage.dispose();
      return;
    }
    _disposeAllTileCaches();
    _disposeLandMask();
    _basemapImage?.dispose();

    _activeBasemap = basemap;
    _basemapImage = newImage;
    _projection = AtlasProjection(bounds: basemap.bounds, mapSize: basemap.size);
    _roads = const [];
    _resetCameraForBasemap(basemap);
    if (_activeEra != null) {
      _ensureLandMaskLoaded();
    }
    if (_showRoads) {
      _loadRoadsForActiveBasemap();
    }
    _requestVisibleTiles();
    if (notify) _safeNotify();
  }

  void _resetCameraForBasemap(AtlasBasemap basemap) {
    final proj = _projection;
    if (proj == null) return;
    final centerPx = proj.project(basemap.defaultCenter);
    final baseScale = _viewportSize.isEmpty
        ? 0.22
        : math.max(
            _viewportSize.width / basemap.width,
            _viewportSize.height / basemap.height,
          );
    _camera = _clampCamera(
      AtlasCameraState(
        center: centerPx,
        scale: baseScale * basemap.defaultZoom,
        rotation: 0.0,
      ),
    );
  }

  void _requestVisibleTiles() {
    final bm = _activeBasemap;
    if (bm == null || !bm.hasTiles || _viewportSize.isEmpty) return;

    // Below Level-1 threshold: dispose all high-res tiles so RAM drops back to overview only!
    if (_camera.scale < level1MinScale) {
      _disposeLevel1Tiles();
      _disposeLevel2Tiles();
      return;
    }

    final corners = [
      screenToMap(Offset.zero),
      screenToMap(Offset(_viewportSize.width, 0)),
      screenToMap(Offset(0, _viewportSize.height)),
      screenToMap(Offset(_viewportSize.width, _viewportSize.height)),
    ];
    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final c in corners) {
      if (c.dx < minX) minX = c.dx;
      if (c.dx > maxX) maxX = c.dx;
      if (c.dy < minY) minY = c.dy;
      if (c.dy > maxY) maxY = c.dy;
    }

    final tileW = bm.width / bm.tileCols;
    final tileH = bm.height / bm.tileRows;
    final cStart = (minX / tileW).floor().clamp(0, bm.tileCols - 1);
    final cEnd = (maxX / tileW).floor().clamp(0, bm.tileCols - 1);
    final rStart = (minY / tileH).floor().clamp(0, bm.tileRows - 1);
    final rEnd = (maxY / tileH).floor().clamp(0, bm.tileRows - 1);

    // Adaptive decode width: 640px (~1.5 MB/tile) at medium zoom, full 1280px (~6.2 MB/tile) when zoomed in
    final desiredL1Width = _camera.scale < 0.55 ? 640 : 1280;
    final visibleL1 = <String>{};
    for (var r = rStart; r <= rEnd; r++) {
      for (var c = cStart; c <= cEnd; c++) {
        final key = '${c}_$r';
        visibleL1.add(key);
        final existing = _loadedTiles.remove(key);
        if (existing != null) {
          _loadedTiles[key] = existing;
          // Keep existing tile visible; only upgrade if we zoomed in past half-res
          if (existing.width >= desiredL1Width - 64) {
            continue;
          }
        }
        final loadKey = '${key}_$desiredL1Width';
        if (_loadingTiles.contains(loadKey)) continue;
        _loadingTiles.add(loadKey);
        final targetW = desiredL1Width < 1280 ? desiredL1Width : null;
        dataSource.loadBasemapTile(bm, c, r, targetWidth: targetW).then((img) {
          _loadingTiles.remove(loadKey);
          if (img == null) return;
          if (_disposed ||
              _activeBasemap?.id != bm.id ||
              _camera.scale < level1MinScale) {
            img.dispose();
            return;
          }
          final prev = _loadedTiles[key];
          if (prev != null && prev.width > img.width) {
            // Do not downgrade an already-decoded full-res tile
            img.dispose();
            return;
          }
          prev?.dispose();
          _loadedTiles[key] = img;
          _evictLru(_loadedTiles, visibleL1, maxCachedLevel1Tiles);
          _safeNotify();
        });
      }
    }
    _evictLru(_loadedTiles, visibleL1, maxCachedLevel1Tiles);

    // Level-2 ultra-detail tiles (e.g., SRTM z=10 Holy Land) when zoomed deep
    final detail = bm.detailLayer;
    final proj = _projection;
    if (detail == null || proj == null || _camera.scale < detail.minZoomScale) {
      _disposeLevel2Tiles();
      return;
    }

    final topLeft = proj.project(
      GeoPoint(detail.bounds.maxLat, detail.bounds.minLon),
    );
    final bottomRight = proj.project(
      GeoPoint(detail.bounds.minLat, detail.bounds.maxLon),
    );
    final detailRect = Rect.fromPoints(topLeft, bottomRight);
    final viewRect = Rect.fromLTRB(minX, minY, maxX, maxY);
    if (!detailRect.overlaps(viewRect)) {
      _disposeLevel2Tiles();
      return;
    }

    final dTileW = detailRect.width / detail.tileCols;
    final dTileH = detailRect.height / detail.tileRows;
    final dcStart = ((minX - detailRect.left) / dTileW)
        .floor()
        .clamp(0, detail.tileCols - 1);
    final dcEnd = ((maxX - detailRect.left) / dTileW)
        .floor()
        .clamp(0, detail.tileCols - 1);
    final drStart = ((minY - detailRect.top) / dTileH)
        .floor()
        .clamp(0, detail.tileRows - 1);
    final drEnd = ((maxY - detailRect.top) / dTileH)
        .floor()
        .clamp(0, detail.tileRows - 1);

    final desiredL2Width = _camera.scale < 2.2 ? 640 : 1280;
    final visibleL2 = <String>{};
    for (var r = drStart; r <= drEnd; r++) {
      for (var c = dcStart; c <= dcEnd; c++) {
        final key = '${c}_$r';
        visibleL2.add(key);
        final existing = _loadedDetailTiles.remove(key);
        if (existing != null) {
          _loadedDetailTiles[key] = existing;
          if (existing.width >= desiredL2Width - 64) {
            continue;
          }
        }
        final loadKey = '${key}_$desiredL2Width';
        if (_loadingDetailTiles.contains(loadKey)) continue;
        _loadingDetailTiles.add(loadKey);
        final targetW = desiredL2Width < 1280 ? desiredL2Width : null;
        dataSource.loadDetailTile(detail, c, r, targetWidth: targetW).then((img) {
          _loadingDetailTiles.remove(loadKey);
          if (img == null) return;
          if (_disposed ||
              _activeBasemap?.id != bm.id ||
              _camera.scale < detail.minZoomScale) {
            img.dispose();
            return;
          }
          final prev = _loadedDetailTiles[key];
          if (prev != null && prev.width > img.width) {
            img.dispose();
            return;
          }
          prev?.dispose();
          _loadedDetailTiles[key] = img;
          _evictLru(_loadedDetailTiles, visibleL2, maxCachedLevel2Tiles);
          _safeNotify();
        });
      }
    }
    _evictLru(_loadedDetailTiles, visibleL2, maxCachedLevel2Tiles);
  }

  // --- 2D Coordinate transforms ---

  /// Projects a point in basemap pixel space to screen coordinates.
  Offset mapToScreen(Offset mapPoint) {
    final dx = (mapPoint.dx - _camera.center.dx) * _camera.scale;
    final dy = (mapPoint.dy - _camera.center.dy) * _camera.scale;
    final cosR = math.cos(_camera.rotation);
    final sinR = math.sin(_camera.rotation);
    final rx = dx * cosR - dy * sinR;
    final ry = dx * sinR + dy * cosR;
    return Offset(
      rx + _viewportSize.width / 2.0,
      ry + _viewportSize.height / 2.0,
    );
  }

  /// Unprojects a screen coordinate back into basemap pixel space.
  Offset screenToMap(Offset screenPoint) {
    final sx = screenPoint.dx - _viewportSize.width / 2.0;
    final sy = screenPoint.dy - _viewportSize.height / 2.0;
    final cosR = math.cos(-_camera.rotation);
    final sinR = math.sin(-_camera.rotation);
    final rx = sx * cosR - sy * sinR;
    final ry = sx * sinR + sy * cosR;
    return Offset(
      rx / _camera.scale + _camera.center.dx,
      ry / _camera.scale + _camera.center.dy,
    );
  }

  Offset? geoToScreen(GeoPoint point) {
    final proj = _projection;
    if (proj == null) return null;
    return mapToScreen(proj.project(point));
  }

  GeoPoint? screenToGeo(Offset screenPoint) {
    final proj = _projection;
    if (proj == null) return null;
    return proj.unproject(screenToMap(screenPoint));
  }

  double? metersPerScreenPixel() {
    final proj = _projection;
    if (proj == null || _camera.scale <= 0) return null;
    final centerGeo = proj.unproject(_camera.center);
    return proj.metersPerMapPixel(centerGeo.lat) / _camera.scale;
  }

  // --- Camera manipulation ---

  void setCameraImmediate(AtlasCameraState state) {
    _camera = _clampCamera(state);
    _requestVisibleTiles();
    notifyListeners();
  }

  void panBy(Offset screenDelta) {
    if (_camera.scale <= 0) return;
    final cosR = math.cos(-_camera.rotation);
    final sinR = math.sin(-_camera.rotation);
    final rx = screenDelta.dx * cosR - screenDelta.dy * sinR;
    final ry = screenDelta.dx * sinR + screenDelta.dy * cosR;
    final nextCenter = Offset(
      _camera.center.dx - rx / _camera.scale,
      _camera.center.dy - ry / _camera.scale,
    );

    _camera = _clampCamera(
      AtlasCameraState(
        center: nextCenter,
        scale: _camera.scale,
        rotation: _camera.rotation,
      ),
    );
    _requestVisibleTiles();
    notifyListeners();
  }

  void zoomAt(double scaleFactor, Offset screenFocalPoint) {
    final beforeMap = screenToMap(screenFocalPoint);
    final nextScale = (_camera.scale * scaleFactor).clamp(minScale, maxScale);
    if ((nextScale - _camera.scale).abs() < 1e-6) return;

    final sx = screenFocalPoint.dx - _viewportSize.width / 2.0;
    final sy = screenFocalPoint.dy - _viewportSize.height / 2.0;
    final cosR = math.cos(-_camera.rotation);
    final sinR = math.sin(-_camera.rotation);
    final rx = sx * cosR - sy * sinR;
    final ry = sx * sinR + sy * cosR;

    final nextCenter = Offset(
      beforeMap.dx - rx / nextScale,
      beforeMap.dy - ry / nextScale,
    );

    _camera = _clampCamera(
      AtlasCameraState(
        center: nextCenter,
        scale: nextScale,
        rotation: _camera.rotation,
      ),
    );
    _requestVisibleTiles();
    notifyListeners();
  }

  void zoomIn() {
    zoomAt(1.35, Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0));
  }

  void zoomOut() {
    zoomAt(
      1 / 1.35,
      Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0),
    );
  }

  void setRotation(double radians) {
    _camera = AtlasCameraState(
      center: _camera.center,
      scale: _camera.scale,
      rotation: radians,
    );
    notifyListeners();
  }

  /// Resets rotation back to North up.
  void resetNorth({bool animate = true}) {
    final target = AtlasCameraState(
      center: _camera.center,
      scale: _camera.scale,
      rotation: 0.0,
    );
    _moveTo(target, animate: animate);
  }

  Future<void> flyTo(
    GeoPoint target, {
    double? zoomScale,
    bool animate = true,
    Duration duration = const Duration(milliseconds: 520),
  }) async {
    final proj = _projection;
    if (proj == null) return;
    final mapPt = proj.project(target);
    final nextScale = (zoomScale ?? math.max(_camera.scale, minScale * 3.2))
        .clamp(minScale, maxScale);
    _moveTo(
      _clampCamera(
        AtlasCameraState(
          center: mapPt,
          scale: nextScale,
          rotation: 0.0,
        ),
      ),
      animate: animate,
      duration: duration,
    );
  }

  void fitPoints(
    List<GeoPoint> points, {
    double padding = 72.0,
    bool animate = true,
  }) {
    final proj = _projection;
    if (proj == null || points.isEmpty || _viewportSize.isEmpty) return;
    double minX = double.infinity, maxX = double.negativeInfinity;
    double minY = double.infinity, maxY = double.negativeInfinity;
    for (final p in points) {
      final o = proj.project(p);
      if (o.dx < minX) minX = o.dx;
      if (o.dx > maxX) maxX = o.dx;
      if (o.dy < minY) minY = o.dy;
      if (o.dy > maxY) maxY = o.dy;
    }
    final spanX = math.max(80.0, maxX - minX);
    final spanY = math.max(80.0, maxY - minY);
    final availW = math.max(80.0, _viewportSize.width - padding * 2);
    final availH = math.max(80.0, _viewportSize.height - padding * 2);
    final targetScale =
        math.min(availW / spanX, availH / spanY).clamp(minScale, maxScale);
    final center = Offset((minX + maxX) / 2.0, (minY + maxY) / 2.0);
    _moveTo(
      _clampCamera(
        AtlasCameraState(
          center: center,
          scale: targetScale,
          rotation: 0.0,
        ),
      ),
      animate: animate,
    );
  }

  void _moveTo(
    AtlasCameraState target, {
    bool animate = true,
    Duration duration = const Duration(milliseconds: 480),
  }) {
    if (animate && onAnimateCamera != null) {
      onAnimateCamera!(_camera, target, duration);
    } else {
      _camera = _clampCamera(target);
      _requestVisibleTiles();
      notifyListeners();
    }
  }

  AtlasCameraState _clampCamera(AtlasCameraState state) {
    final bm = _activeBasemap;
    if (bm == null) return state;
    final clampedScale = state.scale.clamp(minScale, maxScale);
    final cx = state.center.dx.clamp(0.0, bm.width);
    final cy = state.center.dy.clamp(0.0, bm.height);
    return AtlasCameraState(
      center: Offset(cx, cy),
      scale: clampedScale,
      rotation: state.rotation,
    );
  }

  // --- Layer toggles, timeline & filters ---

  void setShowPlaces(bool value) {
    if (_showPlaces == value) return;
    _showPlaces = value;
    notifyListeners();
  }

  void setShowRivers(bool value) {
    if (_showRivers == value) return;
    _showRivers = value;
    notifyListeners();
  }

  Future<void> setShowRoads(bool value) async {
    if (_showRoads == value) return;
    _showRoads = value;
    notifyListeners();
    if (value && _roads.isEmpty) {
      await _loadRoadsForActiveBasemap();
    }
  }

  Future<void> _loadRoadsForActiveBasemap() async {
    final bm = _activeBasemap;
    if (bm == null) return;
    _isLoadingRoads = true;
    notifyListeners();
    try {
      _roads = await dataSource.loadRoads(basemapId: bm.id);
    } finally {
      _isLoadingRoads = false;
      notifyListeners();
    }
  }

  Future<void> setActiveEra(AtlasEra? era, {int? year}) async {
    _activeEra = era;
    _activeYear =
        era == null ? null : (year ?? ((era.yearStart + era.yearEnd) ~/ 2));
    if (era == null) {
      _disposeLandMask();
    } else {
      _ensureLandMaskLoaded();
    }
    if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
      await _loadRoadsForActiveBasemap();
    }
    notifyListeners();
  }

  void showAllEras() {
    if (_activeEra == null && _activeYear == null) return;
    _activeEra = null;
    _activeYear = null;
    _disposeLandMask();
    notifyListeners();
  }

  void setTimelinePosition(double t) {
    if (_eras.isEmpty) return;
    final clamped = t.clamp(0.0, 0.99999);
    final scaled = clamped * _eras.length;
    final idx = scaled.floor().clamp(0, _eras.length - 1);
    final frac = scaled - idx;
    final era = _eras[idx];
    final year = (era.yearStart + (era.yearEnd - era.yearStart) * frac).round();
    _activeEra = era;
    _activeYear = year;
    _ensureLandMaskLoaded();
    if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
      _loadRoadsForActiveBasemap();
    }
    notifyListeners();
  }

  /// Activates a biblical journey, automatically syncing the active historical
  /// era (`journey.eraId`) so cities, empires, and Roman roads match that period.
  Future<void> setActiveJourney(AtlasJourney? journey) async {
    _activeJourney = journey;
    if (journey != null) {
      final matchingEra =
          _eras.where((e) => e.id == journey.eraId).firstOrNull;
      if (matchingEra != null) {
        _activeEra = matchingEra;
        _activeYear = (matchingEra.yearStart + matchingEra.yearEnd) ~/ 2;
        _ensureLandMaskLoaded();
        if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
          await _loadRoadsForActiveBasemap();
        }
      }
      fitPoints(journey.stops.map((s) => s.location).toList(growable: false));
    }
    notifyListeners();
  }

  void setBookFilter(String? osisBook) {
    if (_bookFilter == osisBook) return;
    _bookFilter = osisBook;
    notifyListeners();
  }

  // --- Scripture reference (Verse / Chapter / Book) lookup & visualization ---

  /// Returns all places attested in an exact verse (accepts USFM `'GEN'`, OSIS `'Gen'`, etc.).
  List<AtlasPlace> placesForVerse(String bookCode, int chapter, int verse) {
    final usfm = AtlasScriptureRef.normalizeBookToUsfm(bookCode);
    if (usfm == null) return const [];
    final ids = _verseIndex[usfm]?['$chapter']?['$verse'];
    if (ids == null || ids.isEmpty) return const [];
    return _resolvePlaceIds(ids);
  }

  /// Returns all places attested anywhere in a chapter (accepts USFM `'GEN'`, OSIS `'Gen'`, etc.).
  List<AtlasPlace> placesForChapter(String bookCode, int chapter) {
    final usfm = AtlasScriptureRef.normalizeBookToUsfm(bookCode);
    if (usfm == null) return const [];
    final chMap = _verseIndex[usfm]?['$chapter'];
    if (chMap == null || chMap.isEmpty) return const [];
    final ids = <String>{};
    for (final list in chMap.values) {
      ids.addAll(list);
    }
    return _resolvePlaceIds(ids);
  }

  /// Returns all places attested in a parsed [AtlasScriptureRef] (book, chapter, or verse).
  List<AtlasPlace> placesForRef(AtlasScriptureRef ref) {
    if (ref.chapter != null && ref.verse != null) {
      return placesForVerse(ref.bookUsfm, ref.chapter!, ref.verse!);
    }
    if (ref.chapter != null) {
      return placesForChapter(ref.bookUsfm, ref.chapter!);
    }
    final bookMap = _verseIndex[ref.bookUsfm];
    if (bookMap == null) return const [];
    final ids = <String>{};
    for (final ch in bookMap.values) {
      for (final list in ch.values) {
        ids.addAll(list);
      }
    }
    return _resolvePlaceIds(ids);
  }

  /// Parses a USFM, OSIS, or localized string (e.g. `'GEN 12:10'`, `'Gen.12'`,
  /// `'Gn 12:10'`, `'Gênesis 12'`) and returns all matching biblical places.
  List<AtlasPlace> placesForReference(String reference) {
    final ref = parseReference(reference);
    if (ref == null) return const [];
    return placesForRef(ref);
  }

  /// Filters the map to show only places attested in [reference] (USFM, OSIS,
  /// or localized book name), selects the matching era if applicable, and frames
  /// all matching places.
  Future<List<AtlasPlace>> focusOnReference(
    String reference, {
    bool syncEra = true,
    bool animate = true,
  }) async {
    final ref = parseReference(reference);
    if (ref == null) return const [];
    return focusOnRef(ref, syncEra: syncEra, animate: animate);
  }

  /// Filters the map to [ref] and frames all matching places on screen.
  Future<List<AtlasPlace>> focusOnRef(
    AtlasScriptureRef ref, {
    bool syncEra = true,
    bool animate = true,
  }) async {
    final matches = placesForRef(ref);
    _activeReference = ref;
    _activeReferencePlaceIds = matches.map((p) => p.id).toSet();

    if (syncEra) {
      final osisBook = ref.bookOsis;
      final era = _eras.where((e) => e.books.contains(osisBook)).firstOrNull;
      if (era != null) {
        _activeEra = era;
        _activeYear = (era.yearStart + era.yearEnd) ~/ 2;
        _ensureLandMaskLoaded();
      }
    }

    if (matches.length == 1) {
      await selectPlace(matches.first, fly: true);
    } else if (matches.length > 1) {
      _selectedPlace = null;
      _selectedPlaceDetail = null;
      fitPoints(
        matches.map((p) => p.location).toList(growable: false),
        animate: animate,
      );
    }
    notifyListeners();
    return matches;
  }

  /// Returns the historical timeline of empires/polities that ruled over [place]
  /// by checking point-in-polygon containment across all [eras].
  List<AtlasPlaceRuler> rulersForPlace(AtlasPlace place) {
    final result = <AtlasPlaceRuler>[];
    for (final era in _eras) {
      for (final poly in era.polygons) {
        if (poly.points.length >= 3 &&
            _pointInPolygon(place.location, poly.points)) {
          result.add(
            AtlasPlaceRuler(
              era: era,
              empireLabel: eraPolygonLabel(era, poly),
              color: poly.color,
            ),
          );
          break;
        }
      }
    }
    return result;
  }

  static bool _pointInPolygon(GeoPoint pt, List<GeoPoint> poly) {
    var inside = false;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final yi = poly[i].lat;
      final xi = poly[i].lon;
      final yj = poly[j].lat;
      final xj = poly[j].lon;
      final intersect = ((yi > pt.lat) != (yj > pt.lat)) &&
          (pt.lon <
              (xj - xi) * (pt.lat - yi) / ((yj - yi) == 0 ? 1e-12 : (yj - yi)) +
                  xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  /// Returns curated journeys associated with [person] (by name or stop overlap).
  List<AtlasJourney> journeysForPerson(AtlasPerson person) {
    final enLower = person.name.toLowerCase();
    final locLower = personName(person).toLowerCase();
    final personPlaces = {
      ...person.placeIds,
      if (person.birthPlaceId != null) person.birthPlaceId!,
      if (person.deathPlaceId != null) person.deathPlaceId!,
    };
    final matches = <AtlasJourney>[];
    for (final j in _journeys) {
      final jEn = j.name.toLowerCase();
      final jLoc = journeyName(j).toLowerCase();
      if (jEn.contains(enLower) ||
          jLoc.contains(locLower) ||
          (enLower == 'moses' && j.id == 'the_exodus') ||
          (enLower == 'jesus' &&
              (j.id == 'passion_week' || j.id == 'flight_to_egypt'))) {
        matches.add(j);
        continue;
      }
      if (personPlaces.length >= 2) {
        final overlap =
            j.stops.where((st) => personPlaces.contains(st.placeId)).length;
        if (overlap >= 3) matches.add(j);
      }
    }
    return matches;
  }

  /// Highlights and frames all places where [person] was born, died, or acted,
  /// and automatically switches the map timeline to the historical era when
  /// [person] lived.
  Future<List<AtlasPlace>> focusOnPerson(
    AtlasPerson person, {
    bool syncEra = true,
    bool animate = true,
  }) async {
    final ids = <String>{
      if (person.birthPlaceId != null) person.birthPlaceId!,
      if (person.deathPlaceId != null) person.deathPlaceId!,
      for (final lp in person.livedPlaces) lp.placeId,
      ...person.placeIds,
    };
    final matches = ids.map(placeById).whereType<AtlasPlace>().toList();
    if (matches.isEmpty) return const [];

    if (syncEra && (person.birthYear != null || person.deathYear != null)) {
      final midYear = (person.birthYear != null && person.deathYear != null)
          ? ((person.birthYear! + person.deathYear!) ~/ 2)
          : (person.birthYear ?? person.deathYear!);
      final targetEra = eraForYear(midYear);
      if (targetEra != null) {
        setActiveEra(targetEra);
      }
    }

    _activeReference = null;
    _activeReferencePlaceIds = const {};
    _activePersonFilter = person;
    _activePersonPlaceIds = matches.map((p) => p.id).toSet();
    _showPlaces = true;
    notifyListeners();

    if (matches.length == 1) {
      await selectPlace(matches.first, fly: true);
    } else {
      _selectedPlace = null;
      _selectedPlaceDetail = null;
      fitPoints(
        matches.map((p) => p.location).toList(growable: false),
        animate: animate,
      );
      notifyListeners();
    }
    return matches;
  }

  /// Clears any active person places filter.
  void clearPersonFilter() {
    if (_activePersonFilter == null) return;
    _activePersonFilter = null;
    _activePersonPlaceIds = const {};
    notifyListeners();
  }

  /// Clears any active verse/chapter/book reference filter.
  void clearReferenceFilter() {
    if (_activeReference == null) return;
    _activeReference = null;
    _activeReferencePlaceIds = const {};
    notifyListeners();
  }

  List<AtlasPlace> _resolvePlaceIds(Iterable<String> ids) {
    final list = <AtlasPlace>[];
    for (final id in ids) {
      final p = _placesById[id];
      if (p != null) list.add(p);
    }
    list.sort((a, b) => b.verseCount.compareTo(a.verseCount));
    return list;
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  // --- Place selection & hit testing ---

  /// Finds the tapped place using only what is actually rendered on screen:
  /// 1. Exact tap inside any visible label rect (so clicking "Jerusalem" always selects Jerusalem).
  /// 2. Nearest visible marker within [hitRadius] screen pixels.
  /// Falls back to geometric search over [visiblePlaces] in headless/test usage.
  AtlasPlace? hitTestPlace(Offset screenPos, {double hitRadius = 18.0}) {
    final proj = _projection;
    if (proj == null || !_showPlaces) return null;

    if (_renderedHitTargets.isNotEmpty) {
      // Pass 1: Direct hit on any rendered label box
      for (final target in _renderedHitTargets) {
        final rect = target.labelRect;
        if (rect != null && rect.inflate(3.0).contains(screenPos)) {
          return target.place;
        }
      }

      // Pass 2: Nearest rendered marker within hitRadius
      final maxDistSq = hitRadius * hitRadius;
      AtlasPlace? best;
      double bestDistSq = double.infinity;
      for (final target in _renderedHitTargets) {
        final dx = target.markerPos.dx - screenPos.dx;
        final dy = target.markerPos.dy - screenPos.dy;
        final dSq = dx * dx + dy * dy;
        if (dSq <= maxDistSq && dSq < bestDistSq) {
          bestDistSq = dSq;
          best = target.place;
        }
      }
      return best;
    }

    // Fallback when painter has not run (e.g. headless unit tests)
    final maxDistSq = hitRadius * hitRadius;
    AtlasPlace? best;
    double bestScore = double.infinity;

    for (final place in visiblePlaces) {
      final pScreen = mapToScreen(proj.project(place.location));
      final dx = pScreen.dx - screenPos.dx;
      final dy = pScreen.dy - screenPos.dy;
      final dSq = dx * dx + dy * dy;
      if (dSq <= maxDistSq) {
        final weighted = dSq - math.min(place.verseCount, 50) * 1.5;
        if (weighted < bestScore) {
          bestScore = weighted;
          best = place;
        }
      }
    }
    return best;
  }

  /// Returns other visible places co-located or very close to [place]
  /// (within [radiusKm]), useful for exploring dense sites like Jerusalem's
  /// gates, pools, and hills from the detail card.
  List<AtlasPlace> nearbyPlaces(
    AtlasPlace place, {
    double radiusKm = 1.8,
    int limit = 14,
  }) {
    final nearby = <AtlasPlace>[];
    for (final candidate in visiblePlaces) {
      if (candidate.id == place.id) continue;
      if (haversineDistanceKm(place.location, candidate.location) <= radiusKm) {
        nearby.add(candidate);
      }
    }
    nearby.sort((a, b) => b.verseCount.compareTo(a.verseCount));
    if (nearby.length > limit) {
      return nearby.sublist(0, limit);
    }
    return nearby;
  }

  Future<void> selectPlace(AtlasPlace? place, {bool fly = false}) async {
    _selectedPlace = place;
    _selectedPlaceDetail = null;
    if (place == null) {
      _isLoadingPlaceDetail = false;
      notifyListeners();
      return;
    }
    _isLoadingPlaceDetail = true;
    notifyListeners();
    if (fly) {
      await flyTo(place.location);
    }
    try {
      final results = await Future.wait<Object?>([
        dataSource.loadPlaceDetail(place, locale: _locale),
        if (_peopleById.isEmpty) dataSource.loadPeople(),
      ]);
      if (_peopleById.isEmpty && results.length > 1) {
        _peopleById = results[1] as Map<String, AtlasPerson>;
      }
      final detail = results[0] as AtlasPlaceDetail?;
      if (_selectedPlace?.id == place.id) {
        _selectedPlaceDetail = detail;
      }
    } finally {
      if (_selectedPlace?.id == place.id) {
        _isLoadingPlaceDetail = false;
        notifyListeners();
      }
    }
  }

  Future<void> selectPlaceBySlug(String slug, {bool fly = true}) async {
    final match = _places.where((p) => p.slug == slug).firstOrNull;
    if (match != null) {
      await selectPlace(match, fly: fly);
    }
  }

  // --- Distance measurement ---

  void setMeasureMode(bool enabled) {
    if (_measureMode == enabled) return;
    _measureMode = enabled;
    if (!enabled) {
      _measurePoints.clear();
    }
    notifyListeners();
  }

  void addMeasurePoint(GeoPoint point) {
    _measurePoints.add(point);
    notifyListeners();
  }

  void undoMeasurePoint() {
    if (_measurePoints.isNotEmpty) {
      _measurePoints.removeLast();
      notifyListeners();
    }
  }

  void clearMeasurePoints() {
    _measurePoints.clear();
    notifyListeners();
  }
}

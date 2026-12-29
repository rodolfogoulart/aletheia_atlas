import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../data/atlas_data_source.dart';
import '../geo/atlas_projection.dart';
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

  /// Center point in basemap pixel space (`0..8192`, `0..4760`).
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

/// Callback invoked when the controller requests an animated camera transition.
typedef AtlasCameraAnimateCallback = void Function(
  AtlasCameraState from,
  AtlasCameraState to,
  Duration duration,
);

/// Manages map data, tiled high-resolution basemap loading, camera transform,
/// localization (`Locale`), 14-era timeline, era-filtered Roman roads,
/// selection, and distance measurement for [AletheiaAtlas].
class AtlasController extends ChangeNotifier {
  AtlasController({
    AtlasDataSource? dataSource,
    this.initialBasemapId = 'biblical_world',
    Locale locale = const Locale('en'),
    this.minScaleFactor = 0.85,
    this.maxScale = 4.5,
  })  : dataSource = dataSource ?? AssetAtlasDataSource(),
        _locale = locale;

  final AtlasDataSource dataSource;
  final String initialBasemapId;
  final double minScaleFactor;
  final double maxScale;

  // --- Localization ---
  Locale _locale;
  Map<String, String> _placeTranslations = const {};

  // --- Data state ---
  bool _isLoading = true;
  Object? _error;
  List<AtlasBasemap> _basemaps = const [];
  AtlasBasemap? _activeBasemap;
  ui.Image? _basemapImage;
  ui.Image? _landMaskImage;
  final Map<String, ui.Image> _loadedTiles = {};
  final Set<String> _loadingTiles = {};
  AtlasProjection? _projection;

  List<AtlasPlace> _places = const [];
  List<AtlasRiver> _rivers = const [];
  List<AtlasRoad> _roads = const [];
  bool _isLoadingRoads = false;
  List<AtlasEra> _eras = const [];
  List<AtlasJourney> _journeys = const [];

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
  String? _bookFilter;
  String _searchQuery = '';
  AtlasPlace? _selectedPlace;
  AtlasPlaceDetail? _selectedPlaceDetail;
  bool _isLoadingPlaceDetail = false;

  // --- Distance measurement ---
  bool _measureMode = false;
  final List<GeoPoint> _measurePoints = [];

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
  AtlasProjection? get projection => _projection;

  List<AtlasPlace> get allPlaces => _places;
  List<AtlasRiver> get rivers => _rivers;
  List<AtlasRoad> get roads => _roads;
  bool get isLoadingRoads => _isLoadingRoads;
  List<AtlasEra> get eras => _eras;
  List<AtlasJourney> get journeys => _journeys;

  Size get viewportSize => _viewportSize;
  AtlasCameraState get camera => _camera;
  double get scale => _camera.scale;
  double get rotation => _camera.rotation;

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

  /// Localized display name for a place according to the active [locale].
  String placeName(AtlasPlace place) {
    return _placeTranslations[place.id] ?? place.name;
  }

  /// Minimum scale that fits the active basemap nicely inside the viewport.
  double get minScale {
    final bm = _activeBasemap;
    if (bm == null || _viewportSize.isEmpty) return 0.1;
    final sx = _viewportSize.width / bm.width;
    final sy = _viewportSize.height / bm.height;
    return math.max(sx, sy) * minScaleFactor;
  }

  /// Places filtered by active basemap bounds, era books, book filter, and search.
  List<AtlasPlace> get visiblePlaces {
    final bm = _activeBasemap;
    if (bm == null) return const [];
    final q = normalizeForSearch(_searchQuery);
    final eraBooks = _activeEra?.books;

    return _places.where((p) {
      if (!bm.bounds.contains(p.location)) return false;
      if (_bookFilter != null && _bookFilter!.isNotEmpty) {
        if (!p.books.contains(_bookFilter)) return false;
      } else if (eraBooks != null && eraBooks.isNotEmpty) {
        if (!p.books.any(eraBooks.contains)) return false;
      }
      if (q.isNotEmpty) {
        final localized = normalizeForSearch(placeName(p));
        final orig = normalizeForSearch(p.name);
        final matchAlt = p.altNames.any((a) => normalizeForSearch(a).contains(q));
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

  /// Updates the active [Locale] and loads place name translations on demand.
  Future<void> setLocale(Locale locale) async {
    if (_locale.languageCode == locale.languageCode &&
        _locale.countryCode == locale.countryCode) {
      return;
    }
    _locale = locale;
    _placeTranslations = await dataSource.loadPlaceTranslations(locale);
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
        dataSource.loadPlaceTranslations(_locale),
      ]);
      _basemaps = results[0] as List<AtlasBasemap>;
      _places = results[1] as List<AtlasPlace>;
      _rivers = results[2] as List<AtlasRiver>;
      _eras = results[3] as List<AtlasEra>;
      _journeys = results[4] as List<AtlasJourney>;
      _placeTranslations = results[5] as Map<String, String>;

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

  /// Updates the viewport size when the widget lays out or resizes.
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

  /// Switches between basemaps if multiple are configured.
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
    final results = await Future.wait([
      dataSource.loadBasemapImage(basemap),
      dataSource.loadLandMaskImage(basemap),
    ]);
    _activeBasemap = basemap;
    _basemapImage = results[0];
    _landMaskImage = results[1];
    _loadedTiles.clear();
    _loadingTiles.clear();
    _projection = AtlasProjection(bounds: basemap.bounds, mapSize: basemap.size);
    _roads = const [];
    _resetCameraForBasemap(basemap);
    if (_showRoads) {
      _loadRoadsForActiveBasemap();
    }
    _requestVisibleTiles();
    if (notify) notifyListeners();
  }

  void _resetCameraForBasemap(AtlasBasemap basemap) {
    final proj = _projection;
    if (proj == null) return;
    final centerPx = proj.project(basemap.defaultCenter);
    final baseScale = _viewportSize.isEmpty
        ? 0.25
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

  /// Lazily loads high-resolution basemap tiles intersecting the current viewport
  /// whenever zoomed beyond overview resolution.
  void _requestVisibleTiles() {
    final bm = _activeBasemap;
    if (bm == null || !bm.hasTiles || _viewportSize.isEmpty) return;
    // Overview is 2048px wide vs 8192px full width (ratio 0.25).
    // Start loading high-res 2048x2380 tiles once zoomed past ~0.26.
    if (_camera.scale < 0.26) return;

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

    for (var r = rStart; r <= rEnd; r++) {
      for (var c = cStart; c <= cEnd; c++) {
        final key = '${c}_$r';
        if (_loadedTiles.containsKey(key) || _loadingTiles.contains(key)) {
          continue;
        }
        _loadingTiles.add(key);
        dataSource.loadBasemapTile(bm, c, r).then((img) {
          _loadingTiles.remove(key);
          if (img != null && _activeBasemap?.id == bm.id) {
            _loadedTiles[key] = img;
            notifyListeners();
          }
        });
      }
    }
  }

  // --- Coordinate transforms ---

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
    zoomAt(1 / 1.35, Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0));
  }

  void setRotation(double radians) {
    _camera = AtlasCameraState(
      center: _camera.center,
      scale: _camera.scale,
      rotation: radians,
    );
    notifyListeners();
  }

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
        AtlasCameraState(center: mapPt, scale: nextScale, rotation: 0.0),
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
        AtlasCameraState(center: center, scale: targetScale, rotation: 0.0),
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

  /// Selects a specific era (or `null` for "Show all").
  Future<void> setActiveEra(AtlasEra? era, {int? year}) async {
    _activeEra = era;
    _activeYear =
        era == null ? null : (year ?? ((era.yearStart + era.yearEnd) ~/ 2));
    if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
      await _loadRoadsForActiveBasemap();
    }
    notifyListeners();
  }

  /// Clears active era filter ("Show all").
  void showAllEras() {
    if (_activeEra == null && _activeYear == null) return;
    _activeEra = null;
    _activeYear = null;
    notifyListeners();
  }

  /// Scrubs the 14-segment timeline (`t` in `0.0..1.0`).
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
    if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
      _loadRoadsForActiveBasemap();
    }
    notifyListeners();
  }

  Future<void> setActiveJourney(AtlasJourney? journey) async {
    _activeJourney = journey;
    if (journey != null) {
      fitPoints(journey.stops.map((s) => s.location).toList(growable: false));
    }
    notifyListeners();
  }

  void setBookFilter(String? osisBook) {
    if (_bookFilter == osisBook) return;
    _bookFilter = osisBook;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  // --- Place selection & hit testing ---

  AtlasPlace? hitTestPlace(Offset screenPos, {double hitRadius = 22.0}) {
    final proj = _projection;
    if (proj == null || !_showPlaces) return null;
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
      final detail = await dataSource.loadPlaceDetail(place);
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

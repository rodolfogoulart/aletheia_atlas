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
    this.pitch = 0.0,
  });

  /// Center point in basemap pixel space (`0..10240`, `0..5952`).
  final Offset center;

  /// Zoom scale (screen pixels per basemap pixel).
  final double scale;

  /// Clockwise rotation in radians (0 = North up).
  final double rotation;

  /// 2.5D perspective tilt in radians (`0.0` flat top-down to `~0.90` ≈ 52°).
  final double pitch;

  static AtlasCameraState lerp(
    AtlasCameraState a,
    AtlasCameraState b,
    double t,
  ) {
    return AtlasCameraState(
      center: Offset.lerp(a.center, b.center, t)!,
      scale: ui.lerpDouble(a.scale, b.scale, t)!,
      rotation: ui.lerpDouble(a.rotation, b.rotation, t)!,
      pitch: ui.lerpDouble(a.pitch, b.pitch, t)!,
    );
  }
}

/// Callback invoked when the controller requests an animated camera transition.
typedef AtlasCameraAnimateCallback = void Function(
  AtlasCameraState from,
  AtlasCameraState to,
  Duration duration,
);

/// Manages map data, tiled high-resolution SRTM basemap loading, 2.5D camera
/// transform (pan/zoom/rotate/pitch), localization (`Locale`), 14-era timeline,
/// era-filtered Roman roads, journey synchronization, and distance measurement.
class AtlasController extends ChangeNotifier {
  AtlasController({
    AtlasDataSource? dataSource,
    this.initialBasemapId = 'biblical_world',
    Locale locale = const Locale('en'),
    this.minScaleFactor = 0.85,
    this.maxScale = 14.0,
    this.maxPitchRadians = 0.90,
  })  : dataSource = dataSource ?? AssetAtlasDataSource(),
        _locale = locale;

  final AtlasDataSource dataSource;
  final String initialBasemapId;
  final double minScaleFactor;
  final double maxScale;
  final double maxPitchRadians;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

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
  final Map<String, ui.Image> _loadedDetailTiles = {};
  final Set<String> _loadingDetailTiles = {};
  AtlasProjection? _projection;

  List<AtlasPlace> _places = const [];
  Map<String, AtlasPlace> _placesById = const {};
  Map<String, Map<String, Map<String, List<String>>>> _verseIndex = const {};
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
    pitch: 0.0,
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
  Map<String, ui.Image> get loadedDetailTiles => _loadedDetailTiles;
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
  double get pitch => _camera.pitch;
  bool get isTiltedOrRotated =>
      _camera.rotation.abs() > 0.02 || _camera.pitch.abs() > 0.02;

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

  /// Localized display name for a place according to the active [locale],
  /// stripping technical OpenBible disambiguation numbers (e.g. `Gilead 1` -> `Gilead`).
  String placeName(AtlasPlace place) {
    final raw = _placeTranslations[place.id] ?? place.name;
    return raw.replaceFirst(_trailingDisambig, '');
  }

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

      if (q.isNotEmpty && AtlasScriptureRef.tryParse(_searchQuery) == null) {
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
        dataSource.loadVerseIndex(),
      ]);
      _basemaps = results[0] as List<AtlasBasemap>;
      _places = results[1] as List<AtlasPlace>;
      _placesById = {for (final p in _places) p.id: p};
      _rivers = results[2] as List<AtlasRiver>;
      _eras = results[3] as List<AtlasEra>;
      _journeys = results[4] as List<AtlasJourney>;
      _placeTranslations = results[5] as Map<String, String>;
      _verseIndex =
          results[6] as Map<String, Map<String, Map<String, List<String>>>>;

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
    final results = await Future.wait([
      dataSource.loadBasemapImage(basemap),
      dataSource.loadLandMaskImage(basemap),
    ]);
    _activeBasemap = basemap;
    _basemapImage = results[0];
    _landMaskImage = results[1];
    _loadedTiles.clear();
    _loadingTiles.clear();
    _loadedDetailTiles.clear();
    _loadingDetailTiles.clear();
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
        pitch: 0.0,
      ),
    );
  }

  void _requestVisibleTiles() {
    final bm = _activeBasemap;
    if (bm == null || !bm.hasTiles || _viewportSize.isEmpty) return;
    // Overview is 2048px wide vs 15360px full width (ratio ~0.133).
    if (_camera.scale < 0.13) return;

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
          if (!_disposed && img != null && _activeBasemap?.id == bm.id) {
            _loadedTiles[key] = img;
            _safeNotify();
          }
        });
      }
    }

    // Level-2 ultra-detail tiles (e.g., SRTM z=10 Holy Land) when zoomed deep
    final detail = bm.detailLayer;
    final proj = _projection;
    if (detail != null && proj != null && _camera.scale >= detail.minZoomScale) {
      final topLeft = proj.project(
        GeoPoint(detail.bounds.maxLat, detail.bounds.minLon),
      );
      final bottomRight = proj.project(
        GeoPoint(detail.bounds.minLat, detail.bounds.maxLon),
      );
      final detailRect = Rect.fromPoints(topLeft, bottomRight);
      final viewRect = Rect.fromLTRB(minX, minY, maxX, maxY);
      if (detailRect.overlaps(viewRect)) {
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

        for (var r = drStart; r <= drEnd; r++) {
          for (var c = dcStart; c <= dcEnd; c++) {
            final key = '${c}_$r';
            if (_loadedDetailTiles.containsKey(key) ||
                _loadingDetailTiles.contains(key)) {
              continue;
            }
            _loadingDetailTiles.add(key);
            dataSource.loadDetailTile(detail, c, r).then((img) {
              _loadingDetailTiles.remove(key);
              if (!_disposed && img != null && _activeBasemap?.id == bm.id) {
                _loadedDetailTiles[key] = img;
                _safeNotify();
              }
            });
          }
        }
      }
    }
  }

  // --- 2.5D Perspective Matrix & exact homography transforms ---

  /// Full 4x4 transform from basemap pixel space (`z=0`) to screen space,
  /// supporting pan, zoom, rotation, and 2.5D perspective tilt ([pitch]).
  Matrix4 get cameraMatrix {
    final m = Matrix4.identity()
      ..translateByDouble(
        _viewportSize.width / 2.0,
        _viewportSize.height / 2.0,
        0.0,
        1.0,
      );
    if (_camera.pitch.abs() > 1e-5) {
      m.setEntry(3, 2, 0.0011);
      m.rotateX(_camera.pitch);
    }
    m
      ..rotateZ(_camera.rotation)
      ..scaleByDouble(_camera.scale, _camera.scale, 1.0, 1.0)
      ..translateByDouble(-_camera.center.dx, -_camera.center.dy, 0.0, 1.0);
    return m;
  }

  /// Projects a point in basemap pixel space to screen coordinates (including 2.5D perspective).
  Offset mapToScreen(Offset mapPoint) {
    return MatrixUtils.transformPoint(cameraMatrix, mapPoint);
  }

  /// Unprojects a screen coordinate back onto the basemap `z=0` plane via
  /// exact 3x3 projective homography inversion.
  Offset screenToMap(Offset screenPoint) {
    final s = cameraMatrix.storage;
    // Column-major 4x4 -> 3x3 homography H for (x, y, 1) -> (x', y', w')
    final a = s[0], b = s[4], c = s[12];
    final d = s[1], e = s[5], f = s[13];
    final g = s[3], h = s[7], i = s[15];

    final det =
        a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    if (det.abs() < 1e-12) return _camera.center;
    final invDet = 1.0 / det;

    final sx = screenPoint.dx;
    final sy = screenPoint.dy;

    final mx = ((e * i - f * h) * sx +
            (c * h - b * i) * sy +
            (b * f - c * e)) *
        invDet;
    final my = ((f * g - d * i) * sx +
            (a * i - c * g) * sy +
            (c * d - a * f)) *
        invDet;
    final mw = ((d * h - e * g) * sx +
            (b * g - a * h) * sy +
            (a * e - b * d)) *
        invDet;

    if (mw.abs() < 1e-9) return _camera.center;
    return Offset(mx / mw, my / mw);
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
    final centerScreen =
        Offset(_viewportSize.width / 2.0, _viewportSize.height / 2.0);
    final before = screenToMap(centerScreen);
    final after = screenToMap(centerScreen - screenDelta);
    final nextCenter = _camera.center + (after - before);

    _camera = _clampCamera(
      AtlasCameraState(
        center: nextCenter,
        scale: _camera.scale,
        rotation: _camera.rotation,
        pitch: _camera.pitch,
      ),
    );
    _requestVisibleTiles();
    notifyListeners();
  }

  void zoomAt(double scaleFactor, Offset screenFocalPoint) {
    final beforeMap = screenToMap(screenFocalPoint);
    final nextScale = (_camera.scale * scaleFactor).clamp(minScale, maxScale);
    if ((nextScale - _camera.scale).abs() < 1e-6) return;

    // Temporarily update scale and re-align focal point on the z=0 plane
    _camera = AtlasCameraState(
      center: _camera.center,
      scale: nextScale,
      rotation: _camera.rotation,
      pitch: _camera.pitch,
    );
    final afterMap = screenToMap(screenFocalPoint);
    final nextCenter = _camera.center + (beforeMap - afterMap);

    _camera = _clampCamera(
      AtlasCameraState(
        center: nextCenter,
        scale: nextScale,
        rotation: _camera.rotation,
        pitch: _camera.pitch,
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
      pitch: _camera.pitch,
    );
    notifyListeners();
  }

  void setPitch(double radians) {
    final clamped = radians.clamp(0.0, maxPitchRadians);
    if ((clamped - _camera.pitch).abs() < 1e-5) return;
    _camera = AtlasCameraState(
      center: _camera.center,
      scale: _camera.scale,
      rotation: _camera.rotation,
      pitch: clamped,
    );
    notifyListeners();
  }

  /// Resets both rotation (North up) and 2.5D tilt (flat top-down).
  void resetNorth({bool animate = true}) {
    final target = AtlasCameraState(
      center: _camera.center,
      scale: _camera.scale,
      rotation: 0.0,
      pitch: 0.0,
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
          pitch: _camera.pitch,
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
          pitch: _camera.pitch,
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
      pitch: state.pitch.clamp(0.0, maxPitchRadians),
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
    if (_showRoads && roadsAvailableForActiveEra && _roads.isEmpty) {
      await _loadRoadsForActiveBasemap();
    }
    notifyListeners();
  }

  void showAllEras() {
    if (_activeEra == null && _activeYear == null) return;
    _activeEra = null;
    _activeYear = null;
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

  /// Parses a USFM or OSIS string (e.g. `'GEN 12:10'`, `'Gen.12'`, `'ACT 16'`)
  /// and returns all matching biblical places.
  List<AtlasPlace> placesForReference(String reference) {
    final ref = AtlasScriptureRef.tryParse(reference);
    if (ref == null) return const [];
    return placesForRef(ref);
  }

  /// Filters the map to show only places attested in [reference] (USFM or OSIS),
  /// selects the matching era if applicable, and frames all matching places.
  Future<List<AtlasPlace>> focusOnReference(
    String reference, {
    bool syncEra = true,
    bool animate = true,
  }) async {
    final ref = AtlasScriptureRef.tryParse(reference);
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

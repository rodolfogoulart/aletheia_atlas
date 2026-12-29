import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../controller/atlas_controller.dart';
import '../geo/atlas_projection.dart';
import '../models/atlas_models.dart';
import '../theme/atlas_theme.dart';

/// Pre-built [ui.Path] cache in basemap pixel space so panning and zooming
/// never re-project thousands of vertices on every frame.
class AtlasVectorCache {
  String? _basemapId;
  int _riverCount = -1;
  int _roadCount = -1;
  String? _eraId;

  List<({ui.Path path, int rank})> riverPaths = const [];
  List<({ui.Path path, AtlasRoadType type, AtlasRoadCertainty certainty})>
      roadPaths = const [];
  List<({ui.Path path, AtlasEraPolygon poly, Offset centroid})> eraPolygons =
      const [];

  void ensureBuilt({
    required String basemapId,
    required AtlasProjection projection,
    required List<AtlasRiver> rivers,
    required List<AtlasRoad> roads,
    required AtlasEra? activeEra,
  }) {
    final basemapChanged = _basemapId != basemapId;
    if (basemapChanged || _riverCount != rivers.length) {
      riverPaths = rivers.map((r) {
        final path = _buildPolylinePath(projection, r.points);
        return (path: path, rank: r.rank);
      }).toList(growable: false);
      _riverCount = rivers.length;
    }

    if (basemapChanged || _roadCount != roads.length) {
      roadPaths = roads.map((r) {
        final path = _buildPolylinePath(projection, r.points);
        return (path: path, type: r.type, certainty: r.certainty);
      }).toList(growable: false);
      _roadCount = roads.length;
    }

    final nextEraId = activeEra?.id;
    if (basemapChanged || _eraId != nextEraId) {
      if (activeEra == null) {
        eraPolygons = const [];
      } else {
        eraPolygons = activeEra.polygons.where((p) => p.points.length >= 3).map(
          (poly) {
            final path = ui.Path();
            double sumX = 0, sumY = 0;
            for (var i = 0; i < poly.points.length; i++) {
              final pt = projection.project(poly.points[i]);
              sumX += pt.dx;
              sumY += pt.dy;
              if (i == 0) {
                path.moveTo(pt.dx, pt.dy);
              } else {
                path.lineTo(pt.dx, pt.dy);
              }
            }
            path.close();
            final centroid = Offset(
              sumX / poly.points.length,
              sumY / poly.points.length,
            );
            return (path: path, poly: poly, centroid: centroid);
          },
        ).toList(growable: false);
      }
      _eraId = nextEraId;
    }

    _basemapId = basemapId;
  }

  static ui.Path _buildPolylinePath(
    AtlasProjection projection,
    List<dynamic> points,
  ) {
    final path = ui.Path();
    if (points.length < 2) return path;
    final first = projection.project(points[0]);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final pt = projection.project(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }
    return path;
  }
}

/// 3-Layer high-FPS canvas renderer:
/// 1. Unified 8192x4760 tiled WebP basemap (overview + on-demand visible 2048px tiles)
/// 2. Coastal-clipped organic Era empires (`BlendMode.dstIn` via land mask),
///    rivers, era-filtered Roman roads (Itiner-e), journeys, and distance ruler
/// 3. Upright empire labels, place markers & collision-avoided localized labels
class AtlasMapPainter extends CustomPainter {
  AtlasMapPainter({
    required this.controller,
    required this.theme,
    required this.vectorCache,
    required this.labelCache,
  }) : super(repaint: controller);

  final AtlasController controller;
  final AtlasThemeData theme;
  final AtlasVectorCache vectorCache;
  final Map<String, TextPainter> labelCache;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = theme.seaBackgroundColor,
    );

    final basemap = controller.activeBasemap;
    final overviewImage = controller.basemapImage;
    final projection = controller.projection;
    if (basemap == null || overviewImage == null || projection == null) return;

    vectorCache.ensureBuilt(
      basemapId: basemap.id,
      projection: projection,
      rivers: controller.rivers,
      roads: controller.roads,
      activeEra: controller.activeEra,
    );

    final cam = controller.camera;
    final fullMapRect = Rect.fromLTWH(0, 0, basemap.width, basemap.height);

    // --- LAYER 1: Unified Tiled WebP Basemap ---
    canvas.save();
    canvas.translate(size.width / 2.0, size.height / 2.0);
    canvas.rotate(cam.rotation);
    canvas.scale(cam.scale);
    canvas.translate(-cam.center.dx, -cam.center.dy);

    // Always draw overview first (guarantees zero blank tiles while high-res tiles load)
    paintImage(
      canvas: canvas,
      rect: fullMapRect,
      image: overviewImage,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
    );

    // Overlay loaded high-resolution tiles (each 2048x2380 -> 8192x4760 total)
    if (basemap.hasTiles && cam.scale >= 0.24 && controller.loadedTiles.isNotEmpty) {
      final tileW = basemap.width / basemap.tileCols;
      final tileH = basemap.height / basemap.tileRows;
      for (var r = 0; r < basemap.tileRows; r++) {
        for (var c = 0; c < basemap.tileCols; c++) {
          final tileImg = controller.loadedTiles['${c}_$r'];
          if (tileImg == null) continue;
          final tileRect = Rect.fromLTWH(c * tileW, r * tileH, tileW, tileH);
          paintImage(
            canvas: canvas,
            rect: tileRect,
            image: tileImg,
            fit: BoxFit.fill,
            filterQuality: FilterQuality.medium,
          );
        }
      }
    }
    canvas.restore();

    // --- LAYER 2a: Organic Era Empires (pixel-perfectly clipped to 10m coastline!) ---
    if (vectorCache.eraPolygons.isNotEmpty) {
      _paintClippedEraPolygons(canvas, size, fullMapRect, cam);
    }

    // --- LAYER 2b–2d: Rivers, Era-Filtered Roman Roads, Journey Route ---
    canvas.save();
    canvas.translate(size.width / 2.0, size.height / 2.0);
    canvas.rotate(cam.rotation);
    canvas.scale(cam.scale);
    canvas.translate(-cam.center.dx, -cam.center.dy);

    if (controller.showRivers) {
      _paintRivers(canvas, cam.scale);
    }

    if (controller.shouldRenderRoads && vectorCache.roadPaths.isNotEmpty) {
      _paintRoads(canvas, cam.scale);
    }

    final journey = controller.activeJourney;
    if (journey != null && journey.stops.length >= 2) {
      _paintJourneyRoute(canvas, projection, journey, cam.scale);
    }

    canvas.restore();

    // --- LAYER 3: Screen-space crisp labels, markers, journey stops, ruler ---
    if (vectorCache.eraPolygons.isNotEmpty) {
      _paintEmpireLabels(canvas, size);
    }

    if (controller.showPlaces) {
      _paintPlacesAndLabels(canvas, size, projection);
    }

    if (journey != null && journey.stops.isNotEmpty) {
      _paintJourneyStops(canvas, size, projection, journey);
    }

    if (controller.measurePoints.isNotEmpty) {
      _paintMeasurement(canvas, projection);
    }
  }

  void _paintClippedEraPolygons(
    Canvas canvas,
    Size size,
    Rect fullMapRect,
    AtlasCameraState cam,
  ) {
    final landMask = controller.landMaskImage;
    final viewportBounds = Offset.zero & size;

    if (landMask != null) {
      canvas.saveLayer(viewportBounds, Paint());
    }

    canvas.save();
    canvas.translate(size.width / 2.0, size.height / 2.0);
    canvas.rotate(cam.rotation);
    canvas.scale(cam.scale);
    canvas.translate(-cam.center.dx, -cam.center.dy);

    for (final item in vectorCache.eraPolygons) {
      // Soft semi-transparent cartographic wash (terrain relief remains visible!)
      canvas.drawPath(
        item.path,
        Paint()
          ..color = item.poly.color.withValues(alpha: 0.34)
          ..style = PaintingStyle.fill,
      );
      // Razor-thin translucent divider (no thick/boxy outlines)
      canvas.drawPath(
        item.path,
        Paint()
          ..color = const Color(0x55FFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9 / cam.scale
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Clip all territory fills strictly to land (zero bleed into sea or lakes)
    if (landMask != null) {
      final srcRect = Rect.fromLTWH(
        0,
        0,
        landMask.width.toDouble(),
        landMask.height.toDouble(),
      );
      canvas.drawImageRect(
        landMask,
        srcRect,
        fullMapRect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..filterQuality = FilterQuality.medium,
      );
    }

    canvas.restore();
    if (landMask != null) {
      canvas.restore();
    }
  }

  void _paintEmpireLabels(Canvas canvas, Size size) {
    final lang = controller.locale.languageCode;
    final viewport = Rect.fromLTWH(-40, -20, size.width + 80, size.height + 40);
    final placed = <Rect>[];

    for (final item in vectorCache.eraPolygons) {
      final label = item.poly.localizedLabel(controller.locale).toUpperCase();
      if (label.isEmpty) continue;
      final pos = controller.mapToScreen(item.centroid);
      if (!viewport.contains(pos)) continue;

      final tp = _getTextPainter(
        key: 'emp_${lang}_${item.poly.label}',
        text: label,
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.8,
          color: theme.hudForegroundColor.withValues(alpha: 0.72),
        ),
      );
      final offset = pos - Offset(tp.width / 2, tp.height / 2);
      final box = Rect.fromLTWH(offset.dx - 4, offset.dy - 2, tp.width + 8, tp.height + 4);
      if (placed.any((r) => r.overlaps(box))) continue;
      placed.add(box);

      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(4)),
        Paint()..color = theme.labelHaloColor.withValues(alpha: 0.52),
      );
      tp.paint(canvas, offset);
    }
  }

  void _paintRivers(Canvas canvas, double scale) {
    final paint = Paint()
      ..color = theme.riverColor.withValues(alpha: 0.72)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final item in vectorCache.riverPaths) {
      final baseWidth = item.rank <= 3 ? 1.8 : 1.1;
      paint.strokeWidth = baseWidth / scale;
      canvas.drawPath(item.path, paint);
    }
  }

  void _paintRoads(Canvas canvas, double scale) {
    final mainPaint = Paint()
      ..color = theme.mainRoadColor.withValues(alpha: 0.78)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4 / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final secondaryPaint = Paint()
      ..color = theme.secondaryRoadColor.withValues(alpha: 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85 / scale
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final showSecondary = scale >= controller.minScale * 2.0;

    for (final item in vectorCache.roadPaths) {
      if (item.type == AtlasRoadType.main) {
        canvas.drawPath(item.path, mainPaint);
      } else if (showSecondary) {
        canvas.drawPath(item.path, secondaryPaint);
      }
    }
  }

  void _paintJourneyRoute(
    Canvas canvas,
    AtlasProjection projection,
    AtlasJourney journey,
    double scale,
  ) {
    final path = ui.Path();
    final first = projection.project(journey.stops.first.location);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < journey.stops.length; i++) {
      final pt = projection.project(journey.stops[i].location);
      path.lineTo(pt.dx, pt.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = theme.labelHaloColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0 / scale
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = journey.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6 / scale
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _paintJourneyStops(
    Canvas canvas,
    Size size,
    AtlasProjection projection,
    AtlasJourney journey,
  ) {
    final badgeFill = Paint()..color = journey.color;
    final badgeStroke = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    for (var i = 0; i < journey.stops.length; i++) {
      final stop = journey.stops[i];
      final pos = controller.mapToScreen(projection.project(stop.location));
      if (pos.dx < -30 ||
          pos.dx > size.width + 30 ||
          pos.dy < -30 ||
          pos.dy > size.height + 30) {
        continue;
      }

      canvas.drawCircle(pos, 9.0, badgeFill);
      canvas.drawCircle(pos, 9.0, badgeStroke);

      final tp = _getTextPainter(
        key: 'jstop_${i + 1}',
        text: '${i + 1}',
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      );
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  void _paintPlacesAndLabels(
    Canvas canvas,
    Size size,
    AtlasProjection projection,
  ) {
    final places = controller.visiblePlaces;
    final selectedId = controller.selectedPlace?.id;
    final zoomRatio = controller.scale / math.max(0.01, controller.minScale);

    final maxLabels = zoomRatio < 1.8
        ? 45
        : zoomRatio < 3.5
            ? 100
            : zoomRatio < 6.0
                ? 180
                : 320;

    final placedRects = <Rect>[];
    final dotFill = Paint()..style = PaintingStyle.fill;
    final dotStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    var labelsDrawn = 0;
    final viewportRect =
        Rect.fromLTWH(-24, -24, size.width + 48, size.height + 48);

    AtlasPlace? selectedPlace;

    for (final place in places) {
      if (place.id == selectedId) {
        selectedPlace = place;
        continue;
      }

      if (controller.searchQuery.isEmpty &&
          zoomRatio < 2.2 &&
          place.verseCount < 3) {
        continue;
      }

      final pos = controller.mapToScreen(projection.project(place.location));
      if (!viewportRect.contains(pos)) continue;

      final isMajor = place.verseCount >= 25;
      final isRegion = place.type == AtlasPlaceType.region;

      if (!isRegion) {
        _drawPlaceMarker(
          canvas: canvas,
          pos: pos,
          place: place,
          isMajor: isMajor,
          isSelected: false,
          fillPaint: dotFill,
          strokePaint: dotStroke,
        );
      }

      if (labelsDrawn < maxLabels) {
        final drawn = _tryPaintLabel(
          canvas: canvas,
          pos: pos,
          place: place,
          isMajor: isMajor,
          isSelected: false,
          placedRects: placedRects,
        );
        if (drawn) labelsDrawn++;
      }
    }

    if (selectedPlace != null) {
      final pos =
          controller.mapToScreen(projection.project(selectedPlace.location));
      if (viewportRect.contains(pos)) {
        _drawPlaceMarker(
          canvas: canvas,
          pos: pos,
          place: selectedPlace,
          isMajor: true,
          isSelected: true,
          fillPaint: dotFill,
          strokePaint: dotStroke,
        );
        _tryPaintLabel(
          canvas: canvas,
          pos: pos,
          place: selectedPlace,
          isMajor: true,
          isSelected: true,
          placedRects: placedRects,
          forceDraw: true,
        );
      }
    }
  }

  void _drawPlaceMarker({
    required Canvas canvas,
    required Offset pos,
    required AtlasPlace place,
    required bool isMajor,
    required bool isSelected,
    required Paint fillPaint,
    required Paint strokePaint,
  }) {
    final radius = isSelected ? 6.0 : (isMajor ? 4.0 : 2.8);
    final baseColor =
        isSelected ? theme.selectedPlaceColor : theme.placeDotColor;

    if (place.type == AtlasPlaceType.mountain) {
      final path = ui.Path()
        ..moveTo(pos.dx, pos.dy - radius - 1.5)
        ..lineTo(pos.dx + radius + 1.0, pos.dy + radius)
        ..lineTo(pos.dx - radius - 1.0, pos.dy + radius)
        ..close();
      fillPaint.color = baseColor;
      canvas.drawPath(path, fillPaint);
      return;
    }

    if (isSelected) {
      canvas.drawCircle(
        pos,
        radius + 4.5,
        Paint()..color = theme.selectedPlaceColor.withValues(alpha: 0.22),
      );
    }

    switch (place.confidence) {
      case PlaceConfidence.secure:
        fillPaint.color = baseColor;
        canvas.drawCircle(pos, radius, fillPaint);
        strokePaint.color = theme.labelHaloColor;
        canvas.drawCircle(pos, radius, strokePaint);
      case PlaceConfidence.probable:
        fillPaint.color = theme.labelHaloColor;
        canvas.drawCircle(pos, radius, fillPaint);
        strokePaint.color = baseColor;
        canvas.drawCircle(pos, radius, strokePaint);
      case PlaceConfidence.proposed:
        fillPaint.color = baseColor.withValues(alpha: 0.35);
        canvas.drawCircle(pos, radius * 0.9, fillPaint);
    }
  }

  bool _tryPaintLabel({
    required Canvas canvas,
    required Offset pos,
    required AtlasPlace place,
    required bool isMajor,
    required bool isSelected,
    required List<Rect> placedRects,
    bool forceDraw = false,
  }) {
    final isRegion = place.type == AtlasPlaceType.region;
    final isWater =
        place.type == AtlasPlaceType.water || place.type == AtlasPlaceType.river;

    final rawName = controller.placeName(place);
    final displayName = isRegion ? rawName.toUpperCase() : rawName;
    final fontSize = isSelected
        ? 13.0
        : isRegion
            ? 10.5
            : isMajor
                ? 12.0
                : 10.5;

    final lang = controller.locale.languageCode;
    final styleKey =
        '${lang}_${place.id}_${isSelected ? 's' : 'n'}_${isMajor ? 'm' : 'r'}';
    final textStyle = TextStyle(
      fontFamily: theme.fontFamily,
      fontSize: fontSize,
      fontWeight: isSelected || isMajor ? FontWeight.w600 : FontWeight.w400,
      fontStyle: isWater || isRegion ? FontStyle.italic : FontStyle.normal,
      letterSpacing: isRegion ? 1.4 : 0.1,
      color: isSelected
          ? theme.selectedPlaceColor
          : isRegion
              ? theme.regionLabelColor
              : isWater
                  ? theme.riverColor
                  : theme.labelColor,
    );

    final tp = _getTextPainter(
      key: styleKey,
      text: displayName,
      style: textStyle,
    );

    final offset = isRegion
        ? Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2)
        : Offset(pos.dx + 6.5, pos.dy - tp.height / 2);

    final box = Rect.fromLTWH(
      offset.dx - 2,
      offset.dy - 1,
      tp.width + 4,
      tp.height + 2,
    );

    if (!forceDraw) {
      for (final other in placedRects) {
        if (other.overlaps(box)) return false;
      }
      placedRects.add(box);
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(3)),
      Paint()
        ..color = theme.labelHaloColor.withValues(alpha: isRegion ? 0.45 : 0.78),
    );
    tp.paint(canvas, offset);
    return true;
  }

  void _paintMeasurement(Canvas canvas, AtlasProjection projection) {
    final pts = controller.measurePoints;
    final screenPts =
        pts.map((p) => controller.mapToScreen(projection.project(p))).toList();

    if (screenPts.length >= 2) {
      final path = ui.Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (var i = 1; i < screenPts.length; i++) {
        path.lineTo(screenPts[i].dx, screenPts[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = theme.measureLineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );

      for (var i = 1; i < pts.length; i++) {
        final km = haversineDistanceKm(pts[i - 1], pts[i]);
        final mid = Offset(
          (screenPts[i - 1].dx + screenPts[i].dx) / 2,
          (screenPts[i - 1].dy + screenPts[i].dy) / 2,
        );
        final label = '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
        final tp = _getTextPainter(
          key: 'leg_$label',
          text: label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: theme.measureLineColor,
          ),
        );
        final box = Rect.fromCenter(
          center: mid,
          width: tp.width + 8,
          height: tp.height + 4,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(4)),
          Paint()..color = theme.hudSurfaceColor,
        );
        tp.paint(canvas, mid - Offset(tp.width / 2, tp.height / 2));
      }
    }

    final pinFill = Paint()..color = theme.measureLineColor;
    final pinStroke = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    for (final p in screenPts) {
      canvas.drawCircle(p, 5.0, pinFill);
      canvas.drawCircle(p, 5.0, pinStroke);
    }
  }

  TextPainter _getTextPainter({
    required String key,
    required String text,
    required TextStyle style,
  }) {
    final cached = labelCache[key];
    if (cached != null) return cached;
    if (labelCache.length > 2000) {
      labelCache.clear();
    }
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    labelCache[key] = tp;
    return tp;
  }

  @override
  bool shouldRepaint(covariant AtlasMapPainter oldDelegate) =>
      oldDelegate.controller != controller || oldDelegate.theme != theme;
}

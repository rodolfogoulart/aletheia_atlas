import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../controller/atlas_controller.dart';
import '../geo/atlas_projection.dart';
import '../models/atlas_models.dart';
import '../models/geo.dart';
import '../theme/atlas_theme.dart';

/// Pre-built composite [ui.Path] cache in basemap pixel space.
///
/// Merges hundreds of river segments and 14,600+ Roman road segments into just
/// 4 composite [ui.Path]s (major/minor rivers, main/secondary roads), reducing
/// per-frame canvas draw calls from ~15,000 to 4.
class AtlasVectorCache {
  String? _basemapId;
  int _riverCount = -1;
  int _roadCount = -1;
  String? _eraId;

  ui.Path? majorRiversPath;
  ui.Path? minorRiversPath;
  ui.Path? mainRoadsPath;
  ui.Path? secondaryRoadsPath;
  bool get hasRoads => mainRoadsPath != null || secondaryRoadsPath != null;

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
      if (rivers.isEmpty) {
        majorRiversPath = null;
        minorRiversPath = null;
      } else {
        final major = ui.Path();
        final minor = ui.Path();
        var hasMajor = false;
        var hasMinor = false;
        for (final r in rivers) {
          if (r.points.length < 2) continue;
          if (r.rank <= 3) {
            _appendPolyline(major, projection, r.points);
            hasMajor = true;
          } else {
            _appendPolyline(minor, projection, r.points);
            hasMinor = true;
          }
        }
        majorRiversPath = hasMajor ? major : null;
        minorRiversPath = hasMinor ? minor : null;
      }
      _riverCount = rivers.length;
    }

    if (basemapChanged || _roadCount != roads.length) {
      if (roads.isEmpty) {
        mainRoadsPath = null;
        secondaryRoadsPath = null;
      } else {
        final main = ui.Path();
        final secondary = ui.Path();
        var hasMain = false;
        var hasSecondary = false;
        for (final r in roads) {
          if (r.points.length < 2) continue;
          if (r.type == AtlasRoadType.main) {
            _appendPolyline(main, projection, r.points);
            hasMain = true;
          } else {
            _appendPolyline(secondary, projection, r.points);
            hasSecondary = true;
          }
        }
        mainRoadsPath = hasMain ? main : null;
        secondaryRoadsPath = hasSecondary ? secondary : null;
      }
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

  static void _appendPolyline(
    ui.Path path,
    AtlasProjection projection,
    List<GeoPoint> points,
  ) {
    final first = projection.project(points[0]);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final pt = projection.project(points[i]);
      path.lineTo(pt.dx, pt.dy);
    }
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

    // --- LAYER 1: Unified Tiled SRTM 3D WebP Basemap ---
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

    // Level-1 high-resolution tiles (15360x9728 SRTM z=8)
    if (basemap.hasTiles &&
        cam.scale >= AtlasController.level1MinScale &&
        controller.loadedTiles.isNotEmpty) {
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

    // Level-2 ultra-detail tiles (SRTM z=10 Holy Land / Levant / Egypt)
    final detail = basemap.detailLayer;
    if (detail != null &&
        cam.scale >= detail.minZoomScale &&
        controller.loadedDetailTiles.isNotEmpty) {
      final topLeft = projection.project(
        GeoPoint(detail.bounds.maxLat, detail.bounds.minLon),
      );
      final bottomRight = projection.project(
        GeoPoint(detail.bounds.minLat, detail.bounds.maxLon),
      );
      final detailRect = Rect.fromPoints(topLeft, bottomRight);
      final dTileW = detailRect.width / detail.tileCols;
      final dTileH = detailRect.height / detail.tileRows;
      for (var r = 0; r < detail.tileRows; r++) {
        for (var c = 0; c < detail.tileCols; c++) {
          final tileImg = controller.loadedDetailTiles['${c}_$r'];
          if (tileImg == null) continue;
          final tileRect = Rect.fromLTWH(
            detailRect.left + c * dTileW,
            detailRect.top + r * dTileH,
            dTileW,
            dTileH,
          );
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

    if (controller.shouldRenderRoads && vectorCache.hasRoads) {
      _paintRoads(canvas, cam.scale);
    }

    final journey = controller.activeJourney;
    if (journey != null && journey.stops.length >= 2) {
      _paintJourneyRoute(canvas, projection, journey, cam.scale);
    }

    canvas.restore();

    // --- LAYER 3: Screen-space crisp labels, markers, journey stops, ruler ---
    // Single unified collision list shared across selected place, journey badges,
    // empire titles, and city/region labels so nothing overlaps.
    final placedRects = <Rect>[];
    final renderedTargets = <AtlasRenderedHitTarget>[];

    if (journey != null && journey.stops.isNotEmpty) {
      _paintJourneyStops(
        canvas,
        size,
        projection,
        journey,
        placedRects,
        renderedTargets,
      );
    }

    if (controller.showPlaces) {
      _paintSelectedPlaceFirst(
        canvas,
        size,
        projection,
        placedRects,
        renderedTargets,
      );
      if (controller.activePersonFilter != null) {
        _paintHighlightedPersonPlaces(
          canvas,
          size,
          projection,
          placedRects,
          renderedTargets,
        );
      }
    }

    if (vectorCache.eraPolygons.isNotEmpty) {
      _paintEmpireLabels(canvas, size, placedRects);
    }

    if (controller.showPlaces) {
      _paintPlacesAndLabels(
        canvas,
        size,
        projection,
        placedRects,
        renderedTargets,
      );
    }

    controller.setRenderedHitTargets(renderedTargets);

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

  void _paintEmpireLabels(Canvas canvas, Size size, List<Rect> placedRects) {
    final activeEra = controller.activeEra;
    if (activeEra == null) return;
    final lang = controller.locale.languageCode;
    final viewport = Rect.fromLTWH(-40, -20, size.width + 80, size.height + 40);

    for (final item in vectorCache.eraPolygons) {
      final label =
          controller.eraPolygonLabel(activeEra, item.poly).toUpperCase();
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
      final box = Rect.fromLTWH(
        offset.dx - 5,
        offset.dy - 3,
        tp.width + 10,
        tp.height + 6,
      );
      if (placedRects.any((r) => r.overlaps(box))) continue;
      placedRects.add(box);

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

    final major = vectorCache.majorRiversPath;
    if (major != null) {
      paint.strokeWidth = 1.8 / scale;
      canvas.drawPath(major, paint);
    }
    final minor = vectorCache.minorRiversPath;
    if (minor != null) {
      paint.strokeWidth = 1.1 / scale;
      canvas.drawPath(minor, paint);
    }
  }

  void _paintRoads(Canvas canvas, double scale) {
    final main = vectorCache.mainRoadsPath;
    if (main != null) {
      canvas.drawPath(
        main,
        Paint()
          ..color = theme.mainRoadColor.withValues(alpha: 0.78)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4 / scale
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final secondary = vectorCache.secondaryRoadsPath;
    if (secondary != null && scale >= controller.minScale * 2.0) {
      canvas.drawPath(
        secondary,
        Paint()
          ..color = theme.secondaryRoadColor.withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85 / scale
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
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
    List<Rect> placedRects,
    List<AtlasRenderedHitTarget> renderedTargets,
  ) {
    final badgeFill = Paint()..color = journey.color;
    final badgeStroke = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    final lang = controller.locale.languageCode;
    final seenLabelsAtPos = <String>{};

    // Pass 1: Draw all numbered badges first so labels never cover a badge
    final stopPositions = <Offset?>[];
    for (var i = 0; i < journey.stops.length; i++) {
      final stop = journey.stops[i];
      final pos = controller.mapToScreen(projection.project(stop.location));
      if (pos.dx < -30 ||
          pos.dx > size.width + 30 ||
          pos.dy < -30 ||
          pos.dy > size.height + 30) {
        stopPositions.add(null);
        continue;
      }
      stopPositions.add(pos);

      canvas.drawCircle(pos, 9.0, badgeFill);
      canvas.drawCircle(pos, 9.0, badgeStroke);
      placedRects.add(Rect.fromCircle(center: pos, radius: 11.0));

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

    // Pass 2: Draw crisp, collision-avoided localized stop names & hit targets
    for (var i = 0; i < journey.stops.length; i++) {
      final pos = stopPositions[i];
      if (pos == null) continue;
      final stop = journey.stops[i];
      final name = controller.journeyStopName(journey, i, stop).trim();
      final linkedPlace = stop.placeId.isNotEmpty
          ? controller.placeById(stop.placeId)
          : null;

      Rect? placedBox;
      final dedupeKey = '${stop.placeId}_${name.toLowerCase()}';
      if (name.isNotEmpty && seenLabelsAtPos.add(dedupeKey)) {
        final labelTp = _getTextPainter(
          key: 'jlabel_${lang}_${journey.id}_${i}_$name',
          text: name,
          style: TextStyle(
            fontFamily: theme.fontFamily,
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: theme.hudForegroundColor,
          ),
        );

        const gap = 12.0;
        const padH = 5.0;
        const padV = 2.0;
        final w = labelTp.width + padH * 2;
        final h = labelTp.height + padV * 2;

        final candidates = <Offset>[
          Offset(pos.dx + gap, pos.dy - h / 2), // right
          Offset(pos.dx - gap - w, pos.dy - h / 2), // left
          Offset(pos.dx - w / 2, pos.dy - gap - h), // above
          Offset(pos.dx - w / 2, pos.dy + gap), // below
        ];

        Offset? chosen;
        for (final cand in candidates) {
          final rect = Rect.fromLTWH(cand.dx, cand.dy, w, h);
          if (rect.left < 4 ||
              rect.right > size.width - 4 ||
              rect.top < 4 ||
              rect.bottom > size.height - 4) {
            continue;
          }
          if (!placedRects.any((r) => r.overlaps(rect))) {
            chosen = cand;
            placedBox = rect;
            break;
          }
        }

        if (chosen != null && placedBox != null) {
          placedRects.add(placedBox);
          final rrect =
              RRect.fromRectAndRadius(placedBox, const Radius.circular(4));
          canvas.drawRRect(
            rrect,
            Paint()..color = theme.labelHaloColor.withValues(alpha: 0.90),
          );
          canvas.drawRRect(
            rrect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.9
              ..color = journey.color.withValues(alpha: 0.55),
          );
          labelTp.paint(canvas, Offset(chosen.dx + padH, chosen.dy + padV));
        }
      }

      if (linkedPlace != null) {
        renderedTargets.add(
          AtlasRenderedHitTarget(
            place: linkedPlace,
            markerPos: pos,
            labelRect: placedBox,
          ),
        );
      }
    }
  }

  /// Draws the currently selected place FIRST and reserves its bounding box
  /// so no other label or marker can ever overlap it.
  void _paintSelectedPlaceFirst(
    Canvas canvas,
    Size size,
    AtlasProjection projection,
    List<Rect> placedRects,
    List<AtlasRenderedHitTarget> renderedTargets,
  ) {
    final selected = controller.selectedPlace;
    if (selected == null) return;
    final viewportRect =
        Rect.fromLTWH(-24, -24, size.width + 48, size.height + 48);
    final pos = controller.mapToScreen(projection.project(selected.location));
    if (!viewportRect.contains(pos)) return;

    final dotFill = Paint()..style = PaintingStyle.fill;
    final dotStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    if (selected.type != AtlasPlaceType.region) {
      _drawPlaceMarker(
        canvas: canvas,
        pos: pos,
        place: selected,
        isMajor: true,
        isSelected: true,
        fillPaint: dotFill,
        strokePaint: dotStroke,
      );
      placedRects.add(Rect.fromCircle(center: pos, radius: 9.0));
    }

    final labelRect = _tryPaintLabel(
      canvas: canvas,
      pos: pos,
      place: selected,
      isMajor: true,
      isSelected: true,
      placedRects: placedRects,
      forceDraw: true,
    );
    renderedTargets.add(
      AtlasRenderedHitTarget(
        place: selected,
        markerPos: pos,
        labelRect: labelRect,
      ),
    );
  }

  /// Draws places where the currently focused biblical person lived/acted
  /// with high visual priority (accent marker + crisp label pill) before
  /// softened era context cities are painted underneath.
  void _paintHighlightedPersonPlaces(
    Canvas canvas,
    Size size,
    AtlasProjection projection,
    List<Rect> placedRects,
    List<AtlasRenderedHitTarget> renderedTargets,
  ) {
    final ids = controller.activePersonPlaceIds;
    if (ids.isEmpty) return;
    final selectedId = controller.selectedPlace?.id;
    final viewport = Rect.fromLTWH(-24, -24, size.width + 48, size.height + 48);
    final pinColor = theme.selectedPlaceColor;
    final lang = controller.locale.languageCode;

    final places = ids
        .where((id) => id != selectedId)
        .map(controller.placeById)
        .whereType<AtlasPlace>()
        .toList(growable: false);

    // Pass 1: Draw all highlighted person pins
    final positions = <(AtlasPlace, Offset)>[];
    for (final place in places) {
      final pos = controller.mapToScreen(projection.project(place.location));
      if (!viewport.contains(pos)) continue;
      positions.add((place, pos));
      canvas.drawCircle(
        pos,
        8.5,
        Paint()..color = pinColor.withValues(alpha: 0.22),
      );
      canvas.drawCircle(pos, 5.2, Paint()..color = pinColor);
      canvas.drawCircle(
        pos,
        5.2,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      placedRects.add(Rect.fromCircle(center: pos, radius: 7.0));
    }

    // Pass 2: Collision-avoided bold labels + clickable hit targets
    for (final (place, pos) in positions) {
      final name = controller.placeName(place);
      final tp = _getTextPainter(
        key: 'pfocus_${lang}_${place.id}_$name',
        text: name,
        style: TextStyle(
          fontFamily: theme.fontFamily,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: theme.hudForegroundColor,
        ),
      );

      const gap = 9.0;
      const padH = 5.0;
      const padV = 2.0;
      final w = tp.width + padH * 2;
      final h = tp.height + padV * 2;

      final candidates = <Offset>[
        Offset(pos.dx + gap, pos.dy - h / 2),
        Offset(pos.dx - gap - w, pos.dy - h / 2),
        Offset(pos.dx - w / 2, pos.dy - gap - h),
        Offset(pos.dx - w / 2, pos.dy + gap),
      ];

      Rect? placedBox;
      Offset? chosen;
      for (final cand in candidates) {
        final rect = Rect.fromLTWH(cand.dx, cand.dy, w, h);
        if (rect.left < 4 ||
            rect.right > size.width - 4 ||
            rect.top < 4 ||
            rect.bottom > size.height - 4) {
          continue;
        }
        if (!placedRects.any((r) => r.overlaps(rect))) {
          chosen = cand;
          placedBox = rect;
          break;
        }
      }

      if (chosen != null && placedBox != null) {
        placedRects.add(placedBox);
        final rrect =
            RRect.fromRectAndRadius(placedBox, const Radius.circular(4));
        canvas.drawRRect(
          rrect,
          Paint()..color = theme.labelHaloColor.withValues(alpha: 0.90),
        );
        canvas.drawRRect(
          rrect,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.9
            ..color = pinColor.withValues(alpha: 0.55),
        );
        tp.paint(canvas, Offset(chosen.dx + padH, chosen.dy + padV));
      }

      renderedTargets.add(
        AtlasRenderedHitTarget(
          place: place,
          markerPos: pos,
          labelRect: placedBox,
        ),
      );
    }
  }

  void _paintPlacesAndLabels(
    Canvas canvas,
    Size size,
    AtlasProjection projection,
    List<Rect> placedRects,
    List<AtlasRenderedHitTarget> renderedTargets,
  ) {
    final places = controller.visiblePlaces;
    final selectedId = controller.selectedPlace?.id;
    final hasActiveJourney = controller.activeJourney != null;
    final journeyPlaceIds = controller.activeJourneyPlaceIds;
    final hasPersonFocus = controller.activePersonFilter != null;
    final personPlaceIds = controller.activePersonPlaceIds;
    final dimContext = hasActiveJourney || hasPersonFocus;
    final zoomRatio = controller.scale / math.max(0.01, controller.minScale);

    final maxLabels = zoomRatio < 1.8
        ? 45
        : zoomRatio < 3.5
            ? 100
            : zoomRatio < 6.0
                ? 190
                : 360;

    final dotFill = Paint()..style = PaintingStyle.fill;
    final dotStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3;

    var labelsDrawn = 0;
    final viewportRect =
        Rect.fromLTWH(-24, -24, size.width + 48, size.height + 48);

    for (final place in places) {
      if (place.id == selectedId) continue;

      final isJourneyStop = journeyPlaceIds.contains(place.id);
      if (hasActiveJourney && isJourneyStop) continue;
      if (hasPersonFocus && personPlaceIds.contains(place.id)) continue;

      if (controller.searchQuery.isEmpty &&
          zoomRatio < 2.2 &&
          place.verseCount < 3) {
        continue;
      }

      final pos = controller.mapToScreen(projection.project(place.location));
      if (!viewportRect.contains(pos)) continue;

      final isMajor = place.verseCount >= 25;
      final isRegion = place.type == AtlasPlaceType.region;

      // Prevent background dots from landing directly on top of an already-drawn label
      final markerBox = Rect.fromCircle(
        center: pos,
        radius: isMajor ? 5.5 : 4.2,
      );
      if (!isRegion && placedRects.any((r) => r.overlaps(markerBox))) {
        continue;
      }

      Rect? labelRect;
      if (labelsDrawn < maxLabels) {
        labelRect = _tryPaintLabel(
          canvas: canvas,
          pos: pos,
          place: place,
          isMajor: isMajor,
          isSelected: false,
          isDimmed: dimContext,
          placedRects: placedRects,
        );
        if (labelRect != null) labelsDrawn++;
      }

      final markerDrawn = !isRegion && (labelRect != null || isMajor);
      if (markerDrawn) {
        _drawPlaceMarker(
          canvas: canvas,
          pos: pos,
          place: place,
          isMajor: isMajor,
          isSelected: false,
          isDimmed: dimContext,
          fillPaint: dotFill,
          strokePaint: dotStroke,
        );
        placedRects.add(markerBox);
      }

      if (labelRect != null || markerDrawn) {
        renderedTargets.add(
          AtlasRenderedHitTarget(
            place: place,
            markerPos: pos,
            labelRect: labelRect,
          ),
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
    bool isDimmed = false,
    required Paint fillPaint,
    required Paint strokePaint,
  }) {
    final radius = isSelected ? 6.2 : (isMajor ? 4.4 : 2.8);
    final rawBaseColor =
        isSelected ? theme.selectedPlaceColor : theme.placeDotColor;
    final baseColor =
        isDimmed ? rawBaseColor.withValues(alpha: 0.45) : rawBaseColor;
    final sub = place.subtype?.toLowerCase();

    if (isSelected) {
      canvas.drawCircle(
        pos,
        radius + 4.8,
        Paint()..color = theme.selectedPlaceColor.withValues(alpha: 0.22),
      );
    }

    // Mountain / hill / mountain range: engraved peak(s)
    if (place.type == AtlasPlaceType.mountain) {
      if (sub == 'mountain range') {
        final twin = ui.Path()
          ..moveTo(pos.dx - 2.2, pos.dy - radius - 0.5)
          ..lineTo(pos.dx + 1.2, pos.dy + radius)
          ..lineTo(pos.dx - radius - 2.2, pos.dy + radius)
          ..close()
          ..moveTo(pos.dx + 2.4, pos.dy - radius + 0.8)
          ..lineTo(pos.dx + radius + 2.2, pos.dy + radius)
          ..lineTo(pos.dx - 0.5, pos.dy + radius)
          ..close();
        fillPaint.color = baseColor;
        canvas.drawPath(twin, fillPaint);
      } else {
        final peak = ui.Path()
          ..moveTo(pos.dx, pos.dy - radius - 1.5)
          ..lineTo(pos.dx + radius + 1.0, pos.dy + radius)
          ..lineTo(pos.dx - radius - 1.0, pos.dy + radius)
          ..close();
        fillPaint.color = baseColor;
        canvas.drawPath(peak, fillPaint);
      }
      return;
    }

    // Campsite: miniature tent silhouette
    if (sub == 'campsite') {
      final tent = ui.Path()
        ..moveTo(pos.dx, pos.dy - radius - 1.2)
        ..lineTo(pos.dx + radius + 1.2, pos.dy + radius)
        ..lineTo(pos.dx - radius - 1.2, pos.dy + radius)
        ..close();
      fillPaint.color = theme.labelHaloColor;
      canvas.drawPath(tent, fillPaint);
      strokePaint
        ..color = baseColor
        ..strokeWidth = 1.4;
      canvas.drawPath(tent, strokePaint);
      return;
    }

    // Fortification / gate / altar / structure: crisp diamond bastion
    if (sub == 'fortification' ||
        sub == 'gate' ||
        sub == 'altar' ||
        sub == 'structure') {
      final diamond = ui.Path()
        ..moveTo(pos.dx, pos.dy - radius - 0.6)
        ..lineTo(pos.dx + radius + 0.6, pos.dy)
        ..lineTo(pos.dx, pos.dy + radius + 0.6)
        ..lineTo(pos.dx - radius - 0.6, pos.dy)
        ..close();
      fillPaint.color = baseColor;
      canvas.drawPath(diamond, fillPaint);
      strokePaint
        ..color = theme.labelHaloColor
        ..strokeWidth = 1.1;
      canvas.drawPath(diamond, strokePaint);
      return;
    }

    // Spring / well / pool / water body: crisp blue ring
    if (sub == 'spring' ||
        sub == 'well' ||
        sub == 'pool' ||
        sub == 'ford' ||
        place.type == AtlasPlaceType.water) {
      final waterColor = isSelected ? theme.selectedPlaceColor : theme.riverColor;
      fillPaint.color = theme.labelHaloColor;
      canvas.drawCircle(pos, radius, fillPaint);
      strokePaint
        ..color = waterColor
        ..strokeWidth = 1.6;
      canvas.drawCircle(pos, radius, strokePaint);
      fillPaint.color = waterColor;
      canvas.drawCircle(pos, radius * 0.42, fillPaint);
      return;
    }

    // Tree / forest / garden: muted olive foliage marker
    if (sub == 'tree' || sub == 'forest' || sub == 'garden') {
      final olive =
          isSelected ? theme.selectedPlaceColor : const Color(0xFF567349);
      fillPaint.color = olive;
      canvas.drawCircle(pos, radius, fillPaint);
      strokePaint
        ..color = theme.labelHaloColor
        ..strokeWidth = 1.2;
      canvas.drawCircle(pos, radius, strokePaint);
      return;
    }

    // Major biblical city: classic cartographic double concentric circle
    if (place.isMajorCity) {
      fillPaint.color = theme.labelHaloColor;
      canvas.drawCircle(pos, radius + 1.2, fillPaint);
      strokePaint
        ..color = baseColor
        ..strokeWidth = 1.3;
      canvas.drawCircle(pos, radius + 1.2, strokePaint);
      fillPaint.color = baseColor;
      canvas.drawCircle(pos, radius * 0.56, fillPaint);
      return;
    }

    // Standard settlement / village styled by scholarly confidence
    switch (place.confidence) {
      case PlaceConfidence.secure:
        fillPaint.color = baseColor;
        canvas.drawCircle(pos, radius, fillPaint);
        strokePaint
          ..color = theme.labelHaloColor
          ..strokeWidth = 1.2;
        canvas.drawCircle(pos, radius, strokePaint);
      case PlaceConfidence.probable:
        fillPaint.color = theme.labelHaloColor;
        canvas.drawCircle(pos, radius, fillPaint);
        strokePaint
          ..color = baseColor
          ..strokeWidth = 1.3;
        canvas.drawCircle(pos, radius, strokePaint);
      case PlaceConfidence.proposed:
        fillPaint.color = baseColor.withValues(alpha: 0.35);
        canvas.drawCircle(pos, radius * 0.9, fillPaint);
    }
  }

  Rect? _tryPaintLabel({
    required Canvas canvas,
    required Offset pos,
    required AtlasPlace place,
    required bool isMajor,
    required bool isSelected,
    bool isDimmed = false,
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
        '${lang}_${place.id}_${isSelected ? 's' : 'n'}_${isMajor ? 'm' : 'r'}_${isDimmed ? 'd' : 'f'}';
    final rawColor = isSelected
        ? theme.selectedPlaceColor
        : isRegion
            ? theme.regionLabelColor
            : isWater
                ? theme.riverColor
                : theme.labelColor;
    final textStyle = TextStyle(
      fontFamily: theme.fontFamily,
      fontSize: fontSize,
      fontWeight: isSelected || isMajor ? FontWeight.w600 : FontWeight.w400,
      fontStyle: isWater || isRegion ? FontStyle.italic : FontStyle.normal,
      letterSpacing: isRegion ? 1.4 : 0.1,
      color: isDimmed ? rawColor.withValues(alpha: 0.55) : rawColor,
    );

    final tp = _getTextPainter(
      key: styleKey,
      text: displayName,
      style: textStyle,
    );

    // Try 4 cartographic candidate positions (right -> left -> top -> bottom)
    // to dramatically reduce collisions in dense areas.
    final candidates = isRegion
        ? [Offset(pos.dx - tp.width / 2, pos.dy - tp.height / 2)]
        : [
            Offset(pos.dx + 7.0, pos.dy - tp.height / 2), // right
            Offset(pos.dx - tp.width - 7.0, pos.dy - tp.height / 2), // left
            Offset(pos.dx - tp.width / 2, pos.dy - tp.height - 6.5), // top
            Offset(pos.dx - tp.width / 2, pos.dy + 6.5), // bottom
          ];

    Offset? chosenOffset;
    Rect? chosenBox;

    for (final cand in candidates) {
      final box = Rect.fromLTWH(
        cand.dx - 3,
        cand.dy - 2,
        tp.width + 6,
        tp.height + 4,
      );
      if (forceDraw || !placedRects.any((other) => other.overlaps(box))) {
        chosenOffset = cand;
        chosenBox = box;
        break;
      }
    }

    if (chosenOffset == null || chosenBox == null) return null;
    placedRects.add(chosenBox);

    final drawRect = Rect.fromLTWH(
      chosenOffset.dx - 2,
      chosenOffset.dy - 1,
      tp.width + 4,
      tp.height + 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(drawRect, const Radius.circular(3)),
      Paint()
        ..color = theme.labelHaloColor.withValues(alpha: isRegion ? 0.50 : 0.82),
    );
    tp.paint(canvas, chosenOffset);
    return drawRect;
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

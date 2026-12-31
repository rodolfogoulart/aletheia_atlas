import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../controller/atlas_controller.dart';
import '../data/atlas_data_source.dart';
import '../models/atlas_models.dart';
import '../rendering/atlas_painter.dart';
import '../theme/atlas_theme.dart';
import 'atlas_hud_widgets.dart';
import 'atlas_ui_config.dart';

/// Builder for replacing the default place detail card with a host-app widget.
typedef AtlasPlaceDetailBuilder = Widget Function(
  BuildContext context,
  AtlasPlace place,
  AtlasPlaceDetail? detail,
  bool isLoading,
  VoidCallback onClose,
);

/// Offline-first interactive biblical atlas widget for Mobile, Desktop, and Web.
class AletheiaAtlas extends StatefulWidget {
  const AletheiaAtlas({
    super.key,
    this.controller,
    this.dataSource,
    this.locale,
    this.initialReference,
    this.theme,
    this.uiConfig = const AtlasUiConfig.full(),
    this.onPlaceSelected,
    this.onVerseReferenceTap,
    this.onEraSelected,
    this.onJourneySelected,
    this.onOpenLink,
    this.placeDetailBuilder,
  });

  /// Optional external controller for programmatic camera and filter control.
  final AtlasController? controller;

  /// Optional custom data source (ignored if [controller] is provided).
  final AtlasDataSource? dataSource;

  /// Optional locale override (e.g. `Locale('pt')` or `Locale('en')`).
  /// When omitted, automatically follows `Localizations.maybeLocaleOf(context)`.
  final Locale? locale;

  /// Optional initial scripture reference to focus on (USFM or OSIS,
  /// e.g. `'GEN 12'`, `'GEN 12:10'`, `'Gen.12'`, `'ACT 16:12'`).
  final String? initialReference;

  /// Visual theme for vectors, markers, labels, and HUD surfaces.
  final AtlasThemeData? theme;

  /// Toggles which built-in UI controls are visible.
  final AtlasUiConfig uiConfig;

  /// Called when the user taps a place marker on the map.
  final ValueChanged<AtlasPlace?>? onPlaceSelected;

  /// Called when the user taps a scripture reference chip (OSIS format, e.g. `Gen.12.10`).
  final ValueChanged<String>? onVerseReferenceTap;

  /// Called when the active historical era changes.
  final ValueChanged<AtlasEra?>? onEraSelected;

  /// Called when the active biblical journey changes.
  final ValueChanged<AtlasJourney?>? onJourneySelected;

  /// Optional callback invoked when the user taps an external link (such as
  /// BibleMapper's ImageFinder). When `null`, external link buttons are hidden.
  final ValueChanged<Uri>? onOpenLink;

  /// Optional custom widget builder for the selected place detail card.
  final AtlasPlaceDetailBuilder? placeDetailBuilder;

  @override
  State<AletheiaAtlas> createState() => _AletheiaAtlasState();
}

class _AletheiaAtlasState extends State<AletheiaAtlas>
    with SingleTickerProviderStateMixin {
  late AtlasController _controller;
  bool _ownsController = false;

  late final AnimationController _animController;
  AtlasCameraState? _animFrom;
  AtlasCameraState? _animTo;

  final AtlasVectorCache _vectorCache = AtlasVectorCache();
  final Map<String, TextPainter> _labelCache = {};

  Offset? _lastFocalPoint;
  double _lastScale = 1.0;
  double _lastRotation = 0.0;
  Offset? _doubleTapLocalPos;
  bool _isRightDragging = false;
  Offset? _lastRightDragPos;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(vsync: this)
      ..addListener(_onCameraAnimationTick);
    _attachController(widget.controller);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncLocale();
  }

  @override
  void didUpdateWidget(covariant AletheiaAtlas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      _detachController();
      _attachController(widget.controller);
    }
    if (widget.locale != oldWidget.locale) {
      _syncLocale();
    }
    if (widget.initialReference != oldWidget.initialReference &&
        widget.initialReference != null) {
      _controller.focusOnReference(widget.initialReference!);
    }
    if (widget.theme != oldWidget.theme) {
      _labelCache.clear();
    }
  }

  void _syncLocale() {
    final resolved =
        widget.locale ?? Localizations.maybeLocaleOf(context) ?? const Locale('en');
    _controller.setLocale(resolved);
  }

  void _attachController(AtlasController? external) {
    if (external != null) {
      _controller = external;
      _ownsController = false;
    } else {
      _controller = AtlasController(
        dataSource: widget.dataSource,
        locale: widget.locale ?? const Locale('en'),
      );
      _ownsController = true;
    }
    _controller.onAnimateCamera = _startCameraAnimation;
    if (_controller.isLoading && _controller.basemaps.isEmpty) {
      _controller.initialize().then((_) {
        if (mounted && widget.initialReference != null) {
          _controller.focusOnReference(widget.initialReference!, animate: false);
        }
      });
    } else if (widget.initialReference != null) {
      _controller.focusOnReference(widget.initialReference!, animate: false);
    }
  }

  void _detachController() {
    _controller.onAnimateCamera = null;
    if (_ownsController) {
      _controller.dispose();
    }
  }

  void _startCameraAnimation(
    AtlasCameraState from,
    AtlasCameraState to,
    Duration duration,
  ) {
    _animFrom = from;
    _animTo = to;
    _animController
      ..duration = duration
      ..forward(from: 0.0);
  }

  void _onCameraAnimationTick() {
    final from = _animFrom;
    final to = _animTo;
    if (from == null || to == null) return;
    final curved = Curves.easeOutCubic.transform(_animController.value);
    _controller.setCameraImmediate(AtlasCameraState.lerp(from, to, curved));
  }

  @override
  void dispose() {
    _animController.dispose();
    _detachController();
    super.dispose();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      _animController.stop();
      final dy = event.scrollDelta.dy;
      if (dy == 0) return;
      final factor = math.pow(1.0018, -dy).toDouble().clamp(0.75, 1.35);
      _controller.zoomAt(factor, event.localPosition);
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (event.buttons == kSecondaryMouseButton) {
      _animController.stop();
      _isRightDragging = true;
      _lastRightDragPos = event.localPosition;
    }
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_isRightDragging && (event.buttons & kSecondaryMouseButton) != 0) {
      final prev = _lastRightDragPos;
      if (prev != null) {
        final delta = event.localPosition - prev;
        // Vertical right-drag adjusts 2.5D perspective tilt (pitch)
        _controller.setPitch(_controller.pitch - delta.dy * 0.006);
        // Horizontal right-drag adjusts bearing rotation
        if (widget.uiConfig.enableRotation) {
          _controller.setRotation(_controller.rotation + delta.dx * 0.005);
        }
      }
      _lastRightDragPos = event.localPosition;
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    _isRightDragging = false;
    _lastRightDragPos = null;
  }

  void _handleScaleStart(ScaleStartDetails details) {
    if (_isRightDragging) return;
    _animController.stop();
    _lastFocalPoint = details.localFocalPoint;
    _lastScale = 1.0;
    _lastRotation = 0.0;
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (_isRightDragging) return;
    final prevFocal = _lastFocalPoint;
    if (prevFocal != null) {
      final delta = details.localFocalPoint - prevFocal;
      if (delta != Offset.zero) {
        _controller.panBy(delta);
      }
    }
    _lastFocalPoint = details.localFocalPoint;

    if (details.pointerCount >= 2) {
      final scaleDelta = details.scale / _lastScale;
      if ((scaleDelta - 1.0).abs() > 0.001) {
        _controller.zoomAt(scaleDelta, details.localFocalPoint);
      }
      _lastScale = details.scale;

      if (widget.uiConfig.enableRotation) {
        final rotDelta = details.rotation - _lastRotation;
        if (rotDelta.abs() > 0.002) {
          _controller.setRotation(_controller.rotation + rotDelta);
        }
        _lastRotation = details.rotation;
      }
    }
  }

  void _handleTapUp(TapUpDetails details) {
    final pos = details.localPosition;
    if (_controller.measureMode) {
      final geo = _controller.screenToGeo(pos);
      if (geo != null) {
        _controller.addMeasurePoint(geo);
      }
      return;
    }

    final hit = _controller.hitTestPlace(pos);
    _controller.selectPlace(hit);
    widget.onPlaceSelected?.call(hit);
  }

  void _handleDoubleTap() {
    final pos = _doubleTapLocalPos;
    if (pos != null) {
      _controller.zoomAt(1.6, pos);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme ?? AtlasThemeData.parchment();
    final ui = widget.uiConfig;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final s = _controller.strings;
        final bottomStackHeight = (ui.hasAnyBottomBarControl ? 56.0 : 0.0) +
            (ui.showTimeline ? 92.0 : 0.0);

        return LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            if (!size.isEmpty && size != _controller.viewportSize) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _controller.updateViewportSize(size);
              });
            }

            return ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Interactive Map Canvas (Mobile, Desktop, Web)
                  MouseRegion(
                    cursor: _controller.measureMode
                        ? SystemMouseCursors.precise
                        : SystemMouseCursors.grab,
                    child: Listener(
                      onPointerSignal: _handlePointerSignal,
                      onPointerDown: _handlePointerDown,
                      onPointerMove: _handlePointerMove,
                      onPointerUp: _handlePointerUp,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onScaleStart: _handleScaleStart,
                        onScaleUpdate: _handleScaleUpdate,
                        onTapUp: _handleTapUp,
                        onDoubleTapDown: (d) =>
                            _doubleTapLocalPos = d.localPosition,
                        onDoubleTap: _handleDoubleTap,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            size: size,
                            painter: AtlasMapPainter(
                              controller: _controller,
                              theme: theme,
                              vectorCache: _vectorCache,
                              labelCache: _labelCache,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // Loading / Error states
                  if (_controller.isLoading)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: theme.hudSurfaceColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.hudBorderColor),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: theme.accentColor,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              s.loadingAtlas,
                              style: TextStyle(color: theme.hudForegroundColor),
                            ),
                          ],
                        ),
                      ),
                    ),

                  if (_controller.error != null)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.hudSurfaceColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: theme.hudBorderColor),
                        ),
                        child: Text(
                          '${s.failedToLoad}: ${_controller.error}',
                          style: TextStyle(color: theme.hudForegroundColor),
                        ),
                      ),
                    ),

                  // Top-left Search Bar
                  if (!_controller.isLoading && ui.showSearchBar)
                    Positioned(
                      top: 12,
                      left: 12,
                      right: size.width < 520 ? 64 : null,
                      child: SafeArea(
                        bottom: false,
                        child: AtlasSearchOverlay(
                          controller: _controller,
                          theme: theme,
                        ),
                      ),
                    ),

                  // Top-right Zoom & North Controls
                  if (!_controller.isLoading && ui.showZoomControls)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: SafeArea(
                        bottom: false,
                        child: AtlasZoomControls(
                          controller: _controller,
                          theme: theme,
                          showNorthReset: ui.showNorthReset,
                        ),
                      ),
                    ),

                  // Active Journey stop-by-stop strip
                  if (!_controller.isLoading &&
                      ui.showJourneySelector &&
                      _controller.activeJourney != null)
                    Positioned(
                      bottom: bottomStackHeight + 18,
                      left: 12,
                      right: size.width < 520 ? 12 : null,
                      child: AtlasJourneyStrip(
                        journey: _controller.activeJourney!,
                        controller: _controller,
                        theme: theme,
                      ),
                    ),

                  // Selected Place Detail Card
                  if (!_controller.isLoading &&
                      ui.showPlaceDetailCard &&
                      _controller.selectedPlace != null)
                    Positioned(
                      bottom: bottomStackHeight + 18,
                      right: 12,
                      left: size.width < 520 ? 12 : null,
                      child: widget.placeDetailBuilder != null
                          ? widget.placeDetailBuilder!(
                              context,
                              _controller.selectedPlace!,
                              _controller.selectedPlaceDetail,
                              _controller.isLoadingPlaceDetail,
                              () => _controller.selectPlace(null),
                            )
                          : AtlasPlaceDetailCard(
                              controller: _controller,
                              place: _controller.selectedPlace!,
                              detail: _controller.selectedPlaceDetail,
                              isLoading: _controller.isLoadingPlaceDetail,
                              theme: theme,
                              onClose: () => _controller.selectPlace(null),
                              onVerseReferenceTap: widget.onVerseReferenceTap,
                              onOpenLink: widget.onOpenLink,
                            ),
                    ),

                  // Bottom-left Scale Bar & Legend
                  if (!_controller.isLoading &&
                      (ui.showScaleBar || ui.showConfidenceLegend) &&
                      _controller.activeJourney == null)
                    Positioned(
                      bottom: bottomStackHeight + 16,
                      left: 12,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (ui.showScaleBar)
                            AtlasScaleBar(
                              controller: _controller,
                              theme: theme,
                            ),
                          if (ui.showScaleBar &&
                              ui.showConfidenceLegend &&
                              size.width >= 680)
                            const SizedBox(width: 8),
                          if (ui.showConfidenceLegend && size.width >= 680)
                            AtlasConfidenceLegend(
                              strings: s,
                              theme: theme,
                            ),
                        ],
                      ),
                    ),

                  // Bottom Dock: 14-Era Timeline + Controls Bar
                  if (!_controller.isLoading &&
                      (ui.showTimeline || ui.hasAnyBottomBarControl))
                    Positioned(
                      bottom: 10,
                      left: 12,
                      right: 12,
                      child: SafeArea(
                        top: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (ui.showTimeline)
                              AtlasTimelineBar(
                                controller: _controller,
                                theme: theme,
                                onEraSelected: widget.onEraSelected,
                              ),
                            if (ui.showTimeline && ui.hasAnyBottomBarControl)
                              const SizedBox(height: 6),
                            if (ui.hasAnyBottomBarControl)
                              AtlasBottomBar(
                                controller: _controller,
                                theme: theme,
                                uiConfig: ui,
                                onJourneySelected: widget.onJourneySelected,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

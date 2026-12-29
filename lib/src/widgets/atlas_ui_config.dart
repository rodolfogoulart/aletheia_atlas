import 'package:flutter/foundation.dart';

/// Controls which built-in UI overlays are displayed by [AletheiaAtlas].
///
/// Use [AtlasUiConfig.full] for a ready-to-use interactive atlas, or
/// [AtlasUiConfig.minimal] to render only the interactive map canvas and build
/// custom controls in your host app.
@immutable
class AtlasUiConfig {
  const AtlasUiConfig({
    this.showZoomControls = true,
    this.showNorthReset = true,
    this.showScaleBar = true,
    this.showLayerToggles = true,
    this.showTimeline = true,
    this.showJourneySelector = true,
    this.showMeasureTool = true,
    this.showSearchBar = true,
    this.showPlaceDetailCard = true,
    this.showConfidenceLegend = true,
    this.enableRotation = true,
  });

  /// All built-in controls enabled.
  const AtlasUiConfig.full() : this();

  /// Map viewport only — all optional HUD overlays hidden.
  const AtlasUiConfig.minimal({this.enableRotation = true})
      : showZoomControls = false,
        showNorthReset = false,
        showScaleBar = false,
        showLayerToggles = false,
        showTimeline = false,
        showJourneySelector = false,
        showMeasureTool = false,
        showSearchBar = false,
        showPlaceDetailCard = false,
        showConfidenceLegend = false;

  final bool showZoomControls;
  final bool showNorthReset;
  final bool showScaleBar;
  final bool showLayerToggles;
  final bool showTimeline;
  final bool showJourneySelector;
  final bool showMeasureTool;
  final bool showSearchBar;
  final bool showPlaceDetailCard;
  final bool showConfidenceLegend;
  final bool enableRotation;

  bool get hasAnyBottomBarControl =>
      showLayerToggles || showJourneySelector || showMeasureTool;
}

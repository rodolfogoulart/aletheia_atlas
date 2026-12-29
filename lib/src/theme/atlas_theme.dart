import 'package:flutter/widgets.dart';

/// Visual styling configuration for [AletheiaAtlas].
@immutable
class AtlasThemeData {
  const AtlasThemeData({
    required this.seaBackgroundColor,
    required this.riverColor,
    required this.mainRoadColor,
    required this.secondaryRoadColor,
    required this.placeDotColor,
    required this.selectedPlaceColor,
    required this.labelColor,
    required this.labelHaloColor,
    required this.regionLabelColor,
    required this.measureLineColor,
    required this.hudSurfaceColor,
    required this.hudBorderColor,
    required this.hudForegroundColor,
    required this.accentColor,
    this.fontFamily,
  });

  final Color seaBackgroundColor;
  final Color riverColor;
  final Color mainRoadColor;
  final Color secondaryRoadColor;
  final Color placeDotColor;
  final Color selectedPlaceColor;
  final Color labelColor;
  final Color labelHaloColor;
  final Color regionLabelColor;
  final Color measureLineColor;
  final Color hudSurfaceColor;
  final Color hudBorderColor;
  final Color hudForegroundColor;
  final Color accentColor;
  final String? fontFamily;

  /// Classic antique-engraved parchment theme matching the bundled WebP maps.
  factory AtlasThemeData.parchment({String? fontFamily}) {
    return AtlasThemeData(
      seaBackgroundColor: const Color(0xFFB7CAD6),
      riverColor: const Color(0xFF5D8AA8),
      mainRoadColor: const Color(0xFF8C4A32),
      secondaryRoadColor: const Color(0xFFAA7458),
      placeDotColor: const Color(0xFF3E3024),
      selectedPlaceColor: const Color(0xFFB03A2E),
      labelColor: const Color(0xFF2B2118),
      labelHaloColor: const Color(0xE6F4EEDF),
      regionLabelColor: const Color(0xFF6B5844),
      measureLineColor: const Color(0xFF1F5F8B),
      hudSurfaceColor: const Color(0xF2F7F2E7),
      hudBorderColor: const Color(0xFFD2C5AE),
      hudForegroundColor: const Color(0xFF2E241B),
      accentColor: const Color(0xFF8C4A32),
      fontFamily: fontFamily,
    );
  }
}

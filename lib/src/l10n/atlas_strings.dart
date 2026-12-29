import 'dart:ui';

import '../models/atlas_models.dart';

/// Lightweight, dependency-free localization strings for [AletheiaAtlas].
///
/// Supports English (`en`, default) and Portuguese (`pt`).
class AtlasStrings {
  const AtlasStrings._({
    required this.isPortuguese,
    required this.searchHint,
    required this.places,
    required this.rivers,
    required this.roads,
    required this.roadsFrom63Bc,
    required this.roadsLoading,
    required this.measure,
    required this.showEverything,
    required this.allEras,
    required this.journeys,
    required this.hideJourney,
    required this.secure,
    required this.probable,
    required this.proposed,
    required this.scriptureReferences,
    required this.modernPrefix,
    required this.versesSuffix,
    required this.refsSuffix,
    required this.loadingAtlas,
    required this.failedToLoad,
    required this.resetNorth,
    required this.zoomIn,
    required this.zoomOut,
    required this.undoPoint,
    required this.clearMeasurement,
    required this.selectJourneyTooltip,
  });

  final bool isPortuguese;
  final String searchHint;
  final String places;
  final String rivers;
  final String roads;
  final String roadsFrom63Bc;
  final String roadsLoading;
  final String measure;
  final String showEverything;
  final String allEras;
  final String journeys;
  final String hideJourney;
  final String secure;
  final String probable;
  final String proposed;
  final String scriptureReferences;
  final String modernPrefix;
  final String versesSuffix;
  final String refsSuffix;
  final String loadingAtlas;
  final String failedToLoad;
  final String resetNorth;
  final String zoomIn;
  final String zoomOut;
  final String undoPoint;
  final String clearMeasurement;
  final String selectJourneyTooltip;

  static const en = AtlasStrings._(
    isPortuguese: false,
    searchHint: 'Search biblical places...',
    places: 'Places',
    rivers: 'Rivers',
    roads: 'Roads',
    roadsFrom63Bc: 'Roads (63 BC+)',
    roadsLoading: 'Roads...',
    measure: 'Measure',
    showEverything: 'Show all',
    allEras: 'All Eras',
    journeys: 'Journeys',
    hideJourney: 'Hide Journey',
    secure: 'Secure',
    probable: 'Probable',
    proposed: 'Proposed',
    scriptureReferences: 'Scripture references',
    modernPrefix: 'Modern',
    versesSuffix: 'verses',
    refsSuffix: 'refs',
    loadingAtlas: 'Loading Atlas...',
    failedToLoad: 'Failed to load atlas',
    resetNorth: 'Reset North',
    zoomIn: 'Zoom in',
    zoomOut: 'Zoom out',
    undoPoint: 'Undo point',
    clearMeasurement: 'Clear measurement',
    selectJourneyTooltip: 'Select biblical journey',
  );

  static const pt = AtlasStrings._(
    isPortuguese: true,
    searchHint: 'Buscar locais bíblicos...',
    places: 'Locais',
    rivers: 'Rios',
    roads: 'Estradas',
    roadsFrom63Bc: 'Estradas (63 a.C.+)',
    roadsLoading: 'Estradas...',
    measure: 'Medir',
    showEverything: 'Mostrar tudo',
    allEras: 'Todas as Eras',
    journeys: 'Jornadas',
    hideJourney: 'Ocultar Jornada',
    secure: 'Seguro',
    probable: 'Provável',
    proposed: 'Proposto',
    scriptureReferences: 'Referências bíblicas',
    modernPrefix: 'Atual',
    versesSuffix: 'versículos',
    refsSuffix: 'refs',
    loadingAtlas: 'Carregando Atlas...',
    failedToLoad: 'Erro ao carregar o atlas',
    resetNorth: 'Alinhar ao Norte',
    zoomIn: 'Aproximar',
    zoomOut: 'Afastar',
    undoPoint: 'Desfazer ponto',
    clearMeasurement: 'Limpar medição',
    selectJourneyTooltip: 'Selecionar jornada bíblica',
  );

  static AtlasStrings of(Locale? locale) {
    if (locale?.languageCode.toLowerCase() == 'pt') {
      return pt;
    }
    return en;
  }

  String formatYear(int year) {
    if (isPortuguese) {
      return year < 0 ? '${-year} a.C.' : '$year d.C.';
    }
    return year < 0 ? '${-year} BC' : 'AD $year';
  }

  String formatYearRange(int start, int end) =>
      '${formatYear(start)} – ${formatYear(end)}';

  String confidenceLabel(PlaceConfidence c) => switch (c) {
        PlaceConfidence.secure => secure,
        PlaceConfidence.probable => probable,
        PlaceConfidence.proposed => proposed,
      };

  String placeTypeLabel(AtlasPlaceType type) {
    if (!isPortuguese) return type.name;
    return switch (type) {
      AtlasPlaceType.city => 'cidade',
      AtlasPlaceType.region => 'região',
      AtlasPlaceType.mountain => 'monte',
      AtlasPlaceType.river => 'rio',
      AtlasPlaceType.water => 'águas',
      AtlasPlaceType.wilderness => 'deserto/vale',
      AtlasPlaceType.island => 'ilha',
      AtlasPlaceType.landmark => 'local',
    };
  }
}

/// Removes diacritics and lowercases text for accent-insensitive Portuguese/English search.
String normalizeForSearch(String input) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçñýÿÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑÝŸ';
  const to = 'aaaaaeeeeiiiiooooouuuucnyyAAAAAEEEEIIIIOOOOOUUUUCNYY';
  final sb = StringBuffer();
  for (var i = 0; i < input.length; i++) {
    final ch = input[i];
    final idx = from.indexOf(ch);
    sb.write(idx >= 0 ? to[idx] : ch);
  }
  return sb.toString().toLowerCase().trim();
}

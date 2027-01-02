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
    required this.confidenceScoreTooltip,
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
    required this.viewPhoto,
    required this.photoOfflineError,
    required this.close,
    required this.photoCreditPrefix,
    required this.openInBrowser,
    required this.moreOnBibleMapper,
    required this.alsoAtLocation,
    required this.eventsHere,
    required this.peopleLinked,
    required this.booksWrittenHere,
    required this.ancientNames,
    required this.bornHere,
    required this.diedHere,
    required this.eventHere,
    required this.bornIn,
    required this.diedIn,
    required this.alsoCalled,
    required this.father,
    required this.mother,
    required this.spouse,
    required this.children,
    required this.relatedPlaces,
    required this.clickForDetails,
    required this.tabOverview,
    required this.tabTimeline,
    required this.tabPeople,
    required this.tabAncient,
    required this.tabVerses,
    required this.whoRuledHere,
    required this.battleTag,
    required this.ancientWriters,
    required this.viewPlacesOnMap,
    required this.lineage,
    required this.journeysLinked,
    required this.whereLivedAndActed,
    required this.showLess,
    required this.playTimeline,
    required this.pauseTimeline,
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
  final String confidenceScoreTooltip;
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
  final String viewPhoto;
  final String photoOfflineError;
  final String close;
  final String photoCreditPrefix;
  final String openInBrowser;
  final String moreOnBibleMapper;
  final String alsoAtLocation;
  final String eventsHere;
  final String peopleLinked;
  final String booksWrittenHere;
  final String ancientNames;
  final String bornHere;
  final String diedHere;
  final String eventHere;
  final String bornIn;
  final String diedIn;
  final String alsoCalled;
  final String father;
  final String mother;
  final String spouse;
  final String children;
  final String relatedPlaces;
  final String clickForDetails;
  final String tabOverview;
  final String tabTimeline;
  final String tabPeople;
  final String tabAncient;
  final String tabVerses;
  final String whoRuledHere;
  final String battleTag;
  final String ancientWriters;
  final String viewPlacesOnMap;
  final String lineage;
  final String journeysLinked;
  final String whereLivedAndActed;
  final String showLess;
  final String playTimeline;
  final String pauseTimeline;

  String moreCount(int n) => isPortuguese ? 'mais $n' : '+$n more';
  String moreGenerations(int n) =>
      isPortuguese ? 'mais $n gerações' : '$n more generations';
  String stopsCount(int n) => isPortuguese ? '$n paradas' : '$n stops';

  String viewPhotosLabel(int count) {
    if (count <= 1) return viewPhoto;
    return isPortuguese ? 'Ver fotos ($count)' : 'View photos ($count)';
  }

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
    confidenceScoreTooltip: 'Confidence score from https://www.openbible.info/',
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
    viewPhoto: 'View photo',
    photoOfflineError: 'Unable to load photo. Check your internet connection.',
    close: 'Close',
    photoCreditPrefix: 'Photo',
    openInBrowser: 'Open in browser',
    moreOnBibleMapper: 'More photos (BibleMapper)',
    alsoAtLocation: 'Also at this location',
    eventsHere: 'Events here',
    peopleLinked: 'People',
    booksWrittenHere: 'Books written here',
    ancientNames: 'Ancient names',
    bornHere: 'Born here',
    diedHere: 'Died here',
    eventHere: 'Events here',
    bornIn: 'Born in',
    diedIn: 'Died in',
    alsoCalled: 'Also called',
    father: 'Father',
    mother: 'Mother',
    spouse: 'Spouse',
    children: 'Children',
    relatedPlaces: 'Related places',
    clickForDetails: 'Click for details',
    tabOverview: 'Overview',
    tabTimeline: 'Timeline',
    tabPeople: 'People',
    tabAncient: 'Ancient',
    tabVerses: 'Verses',
    whoRuledHere: 'Who ruled here',
    battleTag: 'Battle',
    ancientWriters: 'Ancient writers',
    viewPlacesOnMap: 'Show places on map',
    lineage: 'Lineage',
    journeysLinked: 'Tours',
    whereLivedAndActed: 'Where they lived and acted',
    showLess: 'Show less',
    playTimeline: 'Play timeline',
    pauseTimeline: 'Pause timeline',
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
    confidenceScoreTooltip: 'Pontuação de https://www.openbible.info/',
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
    viewPhoto: 'Ver foto real',
    photoOfflineError:
        'Não foi possível carregar a foto. Verifique sua conexão com a internet.',
    close: 'Fechar',
    photoCreditPrefix: 'Foto',
    openInBrowser: 'Abrir no navegador',
    moreOnBibleMapper: 'Mais fotos (BibleMapper)',
    alsoAtLocation: 'Também neste local',
    eventsHere: 'Eventos neste local',
    peopleLinked: 'Personagens',
    booksWrittenHere: 'Livros escritos aqui',
    ancientNames: 'Nomes antigos',
    bornHere: 'Nasceu aqui',
    diedHere: 'Morreu aqui',
    eventHere: 'Atuou em eventos aqui',
    bornIn: 'Nasceu em',
    diedIn: 'Morreu em',
    alsoCalled: 'Também chamado',
    father: 'Pai',
    mother: 'Mãe',
    spouse: 'Cônjuge',
    children: 'Filhos',
    relatedPlaces: 'Locais relacionados',
    clickForDetails: 'Clique para detalhes',
    tabOverview: 'Resumo',
    tabTimeline: 'Linha do Tempo',
    tabPeople: 'Personagens',
    tabAncient: 'Fontes',
    tabVerses: 'Versículos',
    whoRuledHere: 'Quem governou aqui',
    battleTag: 'Batalha',
    ancientWriters: 'Escritores antigos',
    viewPlacesOnMap: 'Ver locais no mapa',
    lineage: 'Linhagem',
    journeysLinked: 'Roteiros',
    whereLivedAndActed: 'Onde viveu e atuou',
    showLess: 'Mostrar menos',
    playTimeline: 'Reproduzir linha do tempo',
    pauseTimeline: 'Pausar linha do tempo',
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

  /// Localized label for granular OpenBible subtypes (e.g. `campsite`, `gate`, `spring`).
  String placeSubtypeLabel(AtlasPlace place) {
    final sub = place.subtype?.toLowerCase();
    if (sub == null || sub.isEmpty) return placeTypeLabel(place.type);
    if (sub == 'settlement') {
      if (place.isMajorCity) {
        return isPortuguese ? 'grande cidade' : 'major city';
      }
      return isPortuguese ? 'cidade / povoado' : 'settlement';
    }
    if (!isPortuguese) return sub;
    return switch (sub) {
      'region' => 'região',
      'people group' => 'povo / tribo',
      'natural area' => 'área natural',
      'mountain' => 'monte',
      'mountain range' => 'cordilheira',
      'mountain ridge' => 'crista',
      'mountain pass' => 'desfiladeiro',
      'hill' => 'colina',
      'cliff' => 'penhasco',
      'rock' => 'rocha',
      'river' => 'rio',
      'wadi' => 'ribeiro / uádi',
      'canal' => 'canal',
      'body of water' => 'mar / lago',
      'spring' => 'fonte',
      'well' => 'poço',
      'pool' => 'tanque',
      'ford' => 'vau',
      'valley' => 'vale',
      'campsite' => 'acampamento',
      'gate' => 'portão',
      'fortification' => 'fortaleza',
      'structure' => 'estrutura',
      'altar' => 'altar',
      'district in settlement' => 'setor urbano',
      'island' => 'ilha',
      'tree' => 'árvore / bosque',
      'forest' => 'floresta',
      'garden' => 'jardim',
      'field' => 'campo',
      'road' => 'estrada',
      'mine' => 'mina',
      'hall' => 'salão',
      'room' => 'recinto',
      'stone heap' => 'marco de pedras',
      'promontory' => 'promontório',
      'special' => 'marco bíblico',
      _ => placeTypeLabel(place.type),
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

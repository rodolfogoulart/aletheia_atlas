import 'dart:math' as math;
import 'dart:ui';

import 'package:aletheia_atlas/aletheia_atlas.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AtlasProjection', () {
    final projection = AtlasProjection(
      bounds: const GeoBounds(
        minLat: 10.0,
        maxLat: 54.0,
        minLon: -11.0,
        maxLon: 74.0,
      ),
      mapSize: const Size(15360, 9728),
    );

    test('project and unproject round-trip accurately on 15360x9728 map', () {
      const jerusalem = GeoPoint(31.7767, 35.2345);
      final px = projection.project(jerusalem);
      expect(px.dx, inInclusiveRange(0, 15360));
      expect(px.dy, inInclusiveRange(0, 9728));

      final back = projection.unproject(px);
      expect(back.lat, closeTo(jerusalem.lat, 1e-5));
      expect(back.lon, closeTo(jerusalem.lon, 1e-5));
    });

    test('metersPerMapPixel returns realistic scale for 15360px Biblical World', () {
      final mPerPx = projection.metersPerMapPixel(34.0);
      // 85 deg lon at 34N ≈ 7840 km across 15360 px ≈ 510 m/px
      expect(mPerPx, inInclusiveRange(470, 550));
    });
  });

  group('Haversine distance', () {
    test('Jerusalem to Bethlehem is ~8-9 km', () {
      const jerusalem = GeoPoint(31.7767, 35.2345);
      const bethlehem = GeoPoint(31.7044, 35.2075);
      final km = haversineDistanceKm(jerusalem, bethlehem);
      expect(km, inInclusiveRange(7.5, 9.5));
    });

    test('Jerusalem to Rome is ~2250-2350 km', () {
      const jerusalem = GeoPoint(31.7767, 35.2345);
      const rome = GeoPoint(41.8902, 12.4922);
      final km = haversineDistanceKm(jerusalem, rome);
      expect(km, inInclusiveRange(2250, 2360));
    });

    test('polylineDistanceKm sums multi-leg routes', () {
      const pts = [
        GeoPoint(31.7767, 35.2345),
        GeoPoint(31.7044, 35.2075),
        GeoPoint(31.5247, 35.1107),
      ];
      final total = polylineDistanceKm(pts);
      final expected = haversineDistanceKm(pts[0], pts[1]) +
          haversineDistanceKm(pts[1], pts[2]);
      expect(total, closeTo(expected, 1e-9));
    });
  });

  group('AssetAtlasDataSource & upgraded datasets', () {
    final dataSource = AssetAtlasDataSource(packageName: null);

    test('loads unified 8192x4760 tiled basemap, 14 eras, 13 journeys, and PT-BR labels', () async {
      final basemaps = await dataSource.loadBasemaps();
      final places = await dataSource.loadPlaces();
      final ptLabels = await dataSource.loadPlaceTranslations(const Locale('pt', 'BR'));
      final rivers = await dataSource.loadRivers();
      final roads = await dataSource.loadRoads(basemapId: 'biblical_world');
      final eras = await dataSource.loadEras();
      final journeys = await dataSource.loadJourneys();

      expect(basemaps.length, 1);
      expect(basemaps.first.width, 15360);
      expect(basemaps.first.height, 9728);
      expect(basemaps.first.hasTiles, isTrue);
      expect(basemaps.first.tileCols, 12);
      expect(basemaps.first.tileRows, 8);
      expect(basemaps.first.detailLayer, isNotNull);
      expect(basemaps.first.detailLayer!.tileCols, 6);
      expect(basemaps.first.detailLayer!.tileRows, 6);
      expect(basemaps.first.landMaskAssetPath, isNotNull);

      // 100% of all 1,309 OpenBible places with coordinates are now included!
      expect(places.length, greaterThanOrEqualTo(1300));
      expect(places.any((p) => p.slug.startsWith('tarshish')), isTrue);
      expect(places.any((p) => p.slug == 'ophir'), isTrue);
      expect(places.any((p) => p.slug.startsWith('sheba')), isTrue);
      expect(places.any((p) => p.slug == 'india'), isTrue);
      expect(places.any((p) => p.slug == 'spain'), isTrue);
      expect(ptLabels.length, greaterThan(1200));
      expect(rivers.length, greaterThan(50));
      expect(roads.length, greaterThan(5000));
      expect(eras.length, 14);
      expect(journeys.length, greaterThanOrEqualTo(70));

      final timelineEvents = await dataSource.loadTimelineEvents();
      expect(timelineEvents.length, greaterThan(200));

      // Verify Portuguese localization, chronological year ranges, subtype, and BibleMapper link
      final jerusalem = places.firstWhere((p) => p.slug == 'jerusalem');
      expect(ptLabels[jerusalem.id], 'Jerusalém');
      expect(jerusalem.yearStart, isNotNull);
      expect(jerusalem.yearEnd, isNotNull);
      expect(jerusalem.subtype, 'settlement');
      expect(jerusalem.isMajorCity, isTrue);
      // Photos are now lazy-loaded in loadPlaceDetail (not hydrated on startup)
      expect(jerusalem.photos, isEmpty);
      expect(places.where((p) => p.bibleMapperLocId != null).length, greaterThan(400));
      final abana = places.firstWhere((p) => p.slug == 'abana');
      expect(abana.bibleMapperLocId, 1015);
      expect(
        abana.bibleMapperImageFinderUrl.toString(),
        contains('locid=1015'),
      );

      // Verify multi-language overlay bundle (assets/data/l10n/pt/)
      final bundlePt = await dataSource.loadLocaleBundle(const Locale('pt', 'BR'));
      expect(bundlePt.eraName(eras.first.id), 'Os Patriarcas');
      final romeJourney =
          journeys.firstWhere((j) => j.name == 'Journey to Rome');
      expect(bundlePt.journeyName(romeJourney.id), 'Viagem a Roma');
      expect(bundlePt.journeyName('hg_david'), 'A vida de Davi');
      expect(bundlePt.riverName('Jordan'), 'Jordão');
      expect(bundlePt.knowledge.books['Ephesians'], 'Efésios');

      // Verify rich biblical people dataset (assets/data/people.json + PT overlay)
      final people = await dataSource.loadPeople();
      expect(people.length, greaterThanOrEqualTo(480));
      final david = people['david_994'];
      expect(david, isNotNull);
      expect(david!.partners.length, greaterThanOrEqualTo(8));
      expect(david.children.length, greaterThanOrEqualTo(20));
      expect(david.lineage, isNotEmpty);
      expect(david.lineageSkipped, greaterThan(20));
      expect(david.livedPlaces.length, greaterThanOrEqualTo(10));
      final moses = people['moses_2108'];
      expect(moses, isNotNull);
      expect(moses!.idViz, startsWith('rec'));
      expect(moses.birthYear, -1570);
      expect(moses.deathYear, -1450);
      expect(moses.birthPlaceId, isNotNull);
      expect(moses.summary, isNotEmpty);
      expect(bundlePt.personName('moses_2108'), 'Moisés');
      // 1-hop relative (Bathsheba, mother of Solomon) is included & localized
      final solomon = people['solomon_2762'];
      expect(solomon?.mother?.id, isNotNull);
      expect(people[solomon!.mother!.id], isNotNull);

      // Verify Viz.Bible + Pleiades + lazy Wikimedia photos in loadPlaceDetail (EN & PT)
      final detailPt = await dataSource.loadPlaceDetail(
        jerusalem,
        locale: const Locale('pt', 'BR'),
      );
      expect(detailPt, isNotNull);
      expect(detailPt!.photos, isNotEmpty);
      expect(detailPt.photos.first.url, startsWith('https://upload.wikimedia.org/'));
      expect(detailPt.photos.first.url, isNot(contains('/thumb/')));
      expect(detailPt.description, isNotEmpty);
      expect(detailPt.events, isNotEmpty);
      expect(detailPt.battles, isNotEmpty);
      expect(detailPt.ancientSources, isNotEmpty);
      expect(detailPt.hasPeople, isTrue);
      expect(
        detailPt.peopleBornIds.length +
            detailPt.peopleDiedIds.length +
            detailPt.peopleVisitedIds.length,
        greaterThan(0),
      );
    });
  });

  group('AtlasController timeline, era-filtered roads, and Locale', () {
    test('filters Roman roads by 63 BC era threshold and supports PT search', () async {
      final controller = AtlasController(
        dataSource: AssetAtlasDataSource(packageName: null),
        locale: const Locale('pt', 'BR'),
      );
      await controller.initialize();
      controller.updateViewportSize(const Size(1024, 720));

      // Roads enabled with no era ("Show all") -> rendered
      await controller.setShowRoads(true);
      expect(controller.shouldRenderRoads, isTrue);

      // Scrub to start of timeline (Patriarchs, ~2100 BC) -> Roman roads hidden!
      controller.setTimelinePosition(0.02);
      expect(controller.activeEra?.id, 'patriarchs');
      expect(controller.roadsAvailableForActiveEra, isFalse);
      expect(controller.shouldRenderRoads, isFalse);

      // Scrub to end of timeline (Apostles' World, AD 33-100) -> Roman roads visible!
      controller.setTimelinePosition(0.96);
      expect(controller.activeEra?.id, 'apostles_world');
      expect(controller.roadsAvailableForActiveEra, isTrue);
      expect(controller.shouldRenderRoads, isTrue);

      // Show all clears era
      controller.showAllEras();
      expect(controller.activeEra, isNull);
      expect(controller.shouldRenderRoads, isTrue);

      // Accent-insensitive Portuguese search
      controller.setSearchQuery('jerusalem');
      expect(
        controller.visiblePlaces.any((p) => controller.placeName(p) == 'Jerusalém'),
        isTrue,
      );

      // Selecting a journey automatically syncs its historical era
      final exodusJourney =
          controller.journeys.firstWhere((j) => j.id == 'the_exodus');
      await controller.setActiveJourney(exodusJourney);
      expect(controller.activeEra?.id, exodusJourney.eraId);
      expect(controller.shouldRenderRoads, isFalse);

      // Camera round-trip with rotation and zoom
      controller.setRotation(math.pi / 6);
      controller.zoomIn();
      const sampleMapPt = Offset(5800, 3400);
      final screenPt = controller.mapToScreen(sampleMapPt);
      final back = controller.screenToMap(screenPt);
      expect(back.dx, closeTo(sampleMapPt.dx, 1e-4));
      expect(back.dy, closeTo(sampleMapPt.dy, 1e-4));

      controller.resetNorth(animate: false);
      expect(controller.rotation, 0.0);

      controller.dispose();
    });
  });

  group('Scripture reference (USFM & OSIS) verse/chapter lookup', () {
    test('AtlasScriptureRef parses USFM, OSIS, and book numbers', () {
      final usfm = AtlasScriptureRef.tryParse('GEN 12:10');
      final osis = AtlasScriptureRef.tryParse('Gen.12.10');
      final byNum = AtlasScriptureRef.fromBookNumber(1, chapter: 12, verse: 10);

      expect(usfm, isNotNull);
      expect(usfm, equals(osis));
      expect(usfm, equals(byNum));
      expect(usfm!.bookUsfm, 'GEN');
      expect(usfm.bookOsis, 'Gen');
      expect(usfm.formatted, 'GEN 12:10');

      expect(AtlasScriptureRef.tryParse('2Kgs.5.12')?.bookUsfm, '2KI');
      expect(AtlasScriptureRef.tryParse('ACT 16')?.formatted, 'ACT 16');

      // Accent-safe & multi-word localized book parsing (PT-BR built-in + custom USFM map)
      expect(AtlasScriptureRef.tryParse('Gênesis 12:10')?.formatted, 'GEN 12:10');
      expect(AtlasScriptureRef.tryParse('1 Reis 6:1')?.formatted, '1KI 6:1');
      expect(AtlasScriptureRef.tryParse('Jz 17:7')?.formatted, 'JDG 17:7');

      final esNames = {'GEN': 'Génesis', 'JDG': 'Jueces'};
      final parsedEs = AtlasScriptureRef.tryParse('Jueces 17:7', bookNames: esNames);
      expect(parsedEs?.formatted, 'JDG 17:7');
      expect(parsedEs?.format(bookNames: esNames), 'Jueces 17:7');
    });

    test('controller formats references with locale abbreviations and custom USFM bookNames', () {
      final controller = AtlasController(
        dataSource: AssetAtlasDataSource(packageName: null),
        locale: const Locale('pt', 'BR'),
      );
      expect(controller.formatReferenceString('Gen.35.19'), 'Gn 35:19');
      expect(controller.formatReferenceString('Judg.17.7'), 'Jz 17:7');
      expect(controller.formatReferenceString('Ruth.1.1'), 'Rt 1:1');

      controller.setBookNames(const {'GEN': 'Gênesis', 'JDG': 'Juízes'});
      expect(controller.formatReferenceString('Gen.35.19'), 'Gênesis 35:19');
      expect(controller.formatReferenceString('Judg.17.7'), 'Juízes 17:7');
      // Unspecified books fall back to locale default abbreviations
      expect(controller.formatReferenceString('Ruth.1.1'), 'Rt 1:1');
      controller.dispose();
    });

    test('controller queries and focuses on verses and chapters without truncation', () async {
      final controller = AtlasController(
        dataSource: AssetAtlasDataSource(packageName: null),
        locale: const Locale('pt', 'BR'),
      );
      await controller.initialize();
      controller.updateViewportSize(const Size(1024, 720));

      // Chapter lookup (USFM and OSIS give identical results)
      final gen12Usfm = controller.placesForChapter('GEN', 12);
      final gen12Osis = controller.placesForReference('Gen.12');
      expect(gen12Usfm.length, greaterThanOrEqualTo(5));
      expect(gen12Usfm.length, equals(gen12Osis.length));

      // Exact verse lookup (untruncated: Jerusalem appears in Acts 21:17!)
      final acts21v17 = controller.placesForReference('ACT 21:17');
      expect(acts21v17.any((p) => p.slug == 'jerusalem'), isTrue);

      // Focus filters visiblePlaces to only Genesis 12 places
      final focused = await controller.focusOnReference('GEN 12', animate: false);
      expect(controller.activeReference?.formatted, 'GEN 12');
      expect(controller.visiblePlaces.length, equals(focused.length));

      controller.clearReferenceFilter();
      expect(controller.activeReference, isNull);

      // Visible-only label hit-testing & co-located nearbyPlaces
      final jerusalem =
          controller.allPlaces.firstWhere((p) => p.slug == 'jerusalem');
      final nearby = controller.nearbyPlaces(jerusalem);
      expect(nearby, isNotEmpty);

      controller.setRenderedHitTargets([
        AtlasRenderedHitTarget(
          place: jerusalem,
          markerPos: const Offset(400, 300),
          labelRect: const Rect.fromLTWH(407, 292, 68, 16),
        ),
      ]);
      // Clicking directly on the "Jerusalem" label text hits Jerusalem (never an invisible sub-place)
      expect(controller.hitTestPlace(const Offset(445, 300))?.id, jerusalem.id);
      // Clicking far from any rendered target returns null
      expect(controller.hitTestPlace(const Offset(100, 100)), isNull);

      controller.dispose();
    });
  });
}

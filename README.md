# aletheia_atlas

An offline-first, zero-third-party-map-engine interactive biblical atlas widget for Flutter (Mobile, Desktop, and Web).

## Features
- **100% Offline & Lightweight:** Regional `.webp` basemaps (*The Biblical World* & *The Holy Land*) paired with compact JSON overlays.
- **3-Layer Canvas Rendering Engine:**
  1. Pre-rendered WebP regional basemap (`ui.Image`) in Web Mercator (`EPSG:3857`)
  2. Vector overlays: rivers, Roman roads (Itiner-e, lazy-loaded), historical era boundaries, biblical journeys, and multi-point distance measurement (Haversine)
  3. Markers & labels rendered directly on `Canvas` with priority filtering, zoom thresholds, collision avoidance (`Rect.overlaps`), and accurate hit-testing
- **Full Optional UI:** Zoom controls, north reset, dynamic scale bar (km/mi), basemap switcher, layer toggles, era timeline, journey selector, place search, and distance ruler — all toggleable via `AtlasUiConfig`.
- **Pluggable `AtlasDataSource`:** Works out-of-the-box with `AssetAtlasDataSource`, or wrap it in your app's custom data source to inject localized place names, Bible verses from your local database, and custom detail sheets.

## Quick Start

```dart
import 'package:aletheia_atlas/aletheia_atlas.dart';
import 'package:flutter/material.dart';

class AtlasScreen extends StatelessWidget {
  const AtlasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AletheiaAtlas(
        onPlaceSelected: (place) {
          debugPrint('Selected: ${place.name} (${place.verseCount} verses)');
        },
      ),
    );
  }
}
```

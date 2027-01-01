# Documentação Técnica — `aletheia_atlas`

Este documento descreve a arquitetura, os datasets, o pipeline de imagens e gestão de memória, o motor de renderização e a API pública do package Flutter **`aletheia_atlas`**.

---

## 1. Visão Geral e Princípios de Arquitetura

O `aletheia_atlas` é um widget Flutter **100% offline-first** e **zero dependências de terceiros** (usa apenas o SDK nativo do Flutter — `Canvas`, `CustomPainter` e `dart:ui`), projetado para rodar de forma idêntica em **Mobile (Android/iOS)**, **Desktop (Windows/macOS/Linux)** e **Web**, sem *PlatformViews* nativos e sem uso de `dart:io` no core.

### Decisões arquiteturais principais
- **Mapa regional recortado e contínuo (`-11°W` a `74°E`, `10°N` a `54°N`):** cobre 100% dos locais bíblicos do OpenBible.info (da Espanha/Társis e Bretanha até a Índia, e dos Alpes até o Mar Vermelho completo, Sabá, Ofir, Etiópia/Cuxe e Golfo Pérsico), sem fronteiras modernas nem poluição visual comercial.
- **Imagens `.webp` diretas em pirâmide de 3 níveis (em vez de shaders GLSL ou `flutter_gpu`/KTX2):** garante compatibilidade idêntica entre Mobile, Desktop e Web, permite relevo cartográfico rico pré-renderizado a partir de altitude real NASA SRTM, e mantém cada textura bem abaixo do limite `GL_MAX_TEXTURE_SIZE = 4096` de GPUs mobile.
- **UI completa porém 100% opcional:** controlada via `AtlasUiConfig` (`AtlasUiConfig.full()`, `AtlasUiConfig.minimal()`, ou flags individuais).
- **Camada de dados desacoplada (`AtlasDataSource`):** funciona *out-of-the-box* com `AssetAtlasDataSource` (lendo `assets/`), mas permite ao app hospedeiro envolver o padrão com `DelegatingAtlasDataSource` para injetar versículos do banco local, traduções próprias ou notas do usuário.

---

## 2. Estrutura do Package

```text
packages/aletheia_atlas/
├── pubspec.yaml
├── README.md
├── DOC.md
├── ATTRIBUTIONS.md                  # Créditos CC BY 4.0 e Domínio Público
├── lib/
│   ├── aletheia_atlas.dart          # Barrel file (API pública)
│   └── src/
│       ├── models/
│       │   ├── geo.dart             # GeoPoint, GeoBounds
│       │   └── atlas_models.dart    # AtlasBasemap, AtlasDetailTileLayer, AtlasPlace,
│       │                            # AtlasPlacePhoto, AtlasRoad, AtlasRiver, AtlasEra, AtlasJourney
│       ├── geo/
│       │   ├── atlas_projection.dart# Web Mercator EPSG:3857 + Haversine
│       │   └── scripture_ref.dart   # AtlasScriptureRef (USFM <-> OSIS <-> livro 1..66)
│       ├── l10n/
│       │   └── atlas_strings.dart   # Traduções EN / PT-BR + busca sem acento
│       ├── data/
│       │   └── atlas_data_source.dart # AtlasDataSource, AssetAtlasDataSource, DelegatingAtlasDataSource
│       ├── controller/
│       │   └── atlas_controller.dart# Câmera 2D, LRU de tiles, timeline, filtros, hit-testing
│       ├── theme/
│       │   └── atlas_theme.dart     # AtlasThemeData (tema pergaminho padrão)
│       ├── rendering/
│       │   └── atlas_painter.dart   # AtlasVectorCache (4 paths compostos) + AtlasMapPainter
│       └── widgets/
│           ├── aletheia_atlas.dart  # Widget principal AletheiaAtlas
│           ├── atlas_ui_config.dart # Flags de visibilidade da UI
│           └── atlas_hud_widgets.dart # Timeline, Busca, Escala, Zoom, Card de Detalhes, Galeria de Fotos
├── assets/
│   ├── basemaps/
│   │   ├── world_overview.webp      # Nível 0 (2048x1298)
│   │   ├── world_land_mask.png      # Máscara costeira RGBA para recorte de impérios
│   │   ├── tiles/                   # Nível 1: 12x8 = 96 tiles (1280x1216 cada = 15360x9728)
│   │   └── tiles_detail/            # Nível 2: 6x6 = 36 tiles SRTM z=10 Terra Santa (1280x1365)
│   └── data/
│       ├── basemaps.json            # Metadados da pirâmide e bounding boxes
│       ├── places.json              # 1.309 locais bíblicos com subtype, anos e BibleMapper ID
│       ├── place_photos.json        # 1.506 fotos únicas Wikimedia Commons (4.149 vínculos)
│       ├── verse_index.json         # Índice completo: 61 livros USFM, 849 capítulos, 5.552 versículos
│       ├── l10n_pt.json             # 389 nomes bíblicos em português (sob demanda)
│       ├── roads_world.json         # 14.662 trechos de estradas romanas (Itiner-e)
│       ├── rivers.json              # 388 trechos de rios (Natural Earth 10m)
│       ├── eras.json                # 14 eras históricas com polígonos de impérios (EN + PT)
│       └── journeys.json            # 13 jornadas bíblicas completas (EN + PT)
├── tool/                            # Pipeline offline (Python) — tool/raw_data/ fica no .gitignore
│   ├── build_basemaps.py            # Gera overview + máscara + tiles Nível 1 (SRTM z=8)
│   ├── build_detail_tiles.py        # Gera tiles Nível 2 Terra Santa (SRTM z=10)
│   ├── build_datasets.py            # Gera places, verse_index, place_photos, roads, rivers, eras, journeys
│   ├── build_l10n_pt.py             # Gera l10n_pt.json (Wikidata + curadoria bíblica PT-BR)
│   └── enrich_wikimedia_photos.py   # Enriquece fotos via API oficial Wikimedia Commons (cache local)
├── example/                         # App Flutter de demonstração (EN/PT, Full/Minimal UI)
└── test/                            # Testes unitários (projeção, Haversine, dados, câmera, USFM/OSIS)
```

---

## 3. Datasets Utilizados e Processamento (`tool/`)

Todos os arquivos brutos baixados ficam em `tool/raw_data/` (ignorado no `.gitignore`) e são compilados para `assets/data/` e `assets/basemaps/`.

| Fonte | Licença | Dados extraídos | Arquivo final |
| :--- | :--- | :--- | :--- |
| **[OpenBible.info](https://www.openbible.info/geo/)** (`ancient.jsonl`, `modern.jsonl`, `image.jsonl`) | CC BY 4.0 | 1.309 locais bíblicos com coordenadas, `subtype` granular (38 tipos originais), grau de certeza (*Seguro / Provável / Proposto*), intervalo cronológico `[yearStart, yearEnd]` derivado dos livros bíblicos, 477 IDs do BibleMapper, índice completo de 5.552 versículos (USFM) e fotos do Wikimedia Commons. | `places.json` (~455 KB), `verse_index.json` (~126 KB), `place_photos.json` (~435 KB) |
| **[Itiner-e](https://itiner-e.org/)** (Zenodo `17122148`, `itinere_roads.geojson`) | CC BY 4.0 | 14.662 trechos de estradas romanas (*Main* e *Secondary*), **reprojetados com fórmula elipsoidal exata `EPSG:3395 → EPSG:4326`** (evitando o erro de ~15–20 km de assumir `EPSG:3857`), simplificados por Douglas-Peucker e carregados sob demanda. | `roads_world.json` (~1,03 MB) |
| **[Natural Earth 10m](https://www.naturalearthdata.com/)** (`land`, `lakes`, `rivers`) | Domínio Público | Linhas costeiras de alta precisão, lagos (Mar Morto, Galileia, etc.), máscara costeira e 388 trechos de rios com nomes EN + PT. | `rivers.json` (~252 KB), `world_land_mask.png` (~102 KB) |
| **NASA SRTM + ETOPO1** (AWS Open Data Mapzen Terrarium `z=8` e `z=10`) | Dados Abertos | Elevação real em metros (`(R*256 + G + B/256) - 32768`) usada para calcular *hillshade* 3D multidirecional (estilo suíço), tinta hipsométrica em pergaminho e batimetria oceânica. | `world_overview.webp` (~284 KB), `tiles/` (~15,4 MB), `tiles_detail/` (~3,2 MB) |
| **Wikidata & Wikimedia Commons API** | CC0 / CC-BY-SA | Rótulos em português para locais com `wikidataId` combinados com curadoria bíblica PT-BR; fotos extras cacheadas em `tool/raw_data/images/wikimedia_cache.json`. | `l10n_pt.json` (~8 KB) |
| **Curadoria histórica própria** | Interno | 14 eras históricas (`2100 a.C.` a `100 d.C.`) com impérios suavizados por subdivisão de Chaikin + 13 jornadas bíblicas passo a passo (EN + PT). | `eras.json`, `journeys.json` |

---

## 4. Tratamento de Imagens e Gestão de Memória (Como e Por quê)

### Por que esse cuidado é crítico?
Um arquivo `.webp` comprimido (~150 KB em disco) é decodificado pelo Flutter em um bitmap **RGBA 32-bit** inteiro na memória RAM/VRAM (`largura × altura × 4 bytes`):
- Um tile antigo de `2560 × 2432` ocupava **~25 MB** na RAM; manter 24 tiles + 9 tiles de detalhe sem descarte ultrapassava **1 GB de RAM**.

### Arquitetura em Pirâmide de 3 Níveis + Otimizações Aplicadas
1. **Nível 0 — Visão Geral (`world_overview.webp`, `2048 × 1298`, ~10,6 MB na RAM):**
   - Carregado uma única vez e mantido sempre como camada de fundo. Garante renderização imediata no primeiro frame e impede telas brancas enquanto tiles de maior detalhe decodificam.
2. **Nível 1 — Mundo Completo (`12 × 8 = 96` tiles de `1280 × 1216` = `15.360 × 9.728` px):**
   - Ativado apenas quando `scale >= 0.24` (`AtlasController.level1MinScale`).
   - Dividir em `1280 px` reduziu cada tile de ~25 MB para **~6,2 MB** (4× menos RAM e 4× mais rápido para decodificar) e evitou carregar grandes áreas fora do viewport.
3. **Nível 2 — Ultra-Detalhe Terra Santa / Levante / Sinai / Delta do Nilo (`6 × 6 = 36` tiles de `1280 × 1365` em SRTM `z=10`):**
   - Sobrepõe-se automaticamente quando `scale >= 1.0` dentro de `30.5°–37.5°E / 28°–34.5°N`, entregando definição de ~110 m/pixel nos cânions e montes de Israel/Jordânia.
4. **Decodificação Adaptativa com `targetWidth` (`ui.instantiateImageCodec`):**
   - Em zoom intermediário (`0.24 ≤ scale < 0.55` no Nível 1; `1.0 ≤ scale < 2.2` no Nível 2), os tiles são decodificados com **`targetWidth: 640`** (**~1,5 MB por tile — 75% menos RAM**).
   - Ao aproximar além desses limiares, o controller faz upgrade transparente para `1280 px` e chama `.dispose()` na textura antiga de `640 px`.
   - A máscara costeira (`world_land_mask.png`) é carregada **somente quando uma Era está ativa**, decodificada com **`targetWidth: 2048`** (~10,6 MB em vez de 42,5 MB) e descartada imediatamente ao clicar em *"Mostrar tudo"*.
5. **Cache LRU com `ui.Image.dispose()` Automático:**
   - O `AssetAtlasDataSource` não retém mais cache infinito de `ui.Image` (e chama `codec.dispose()` após cada decode).
   - O `AtlasController` gerencia o ciclo de vida com LRU (`maxCachedLevel1Tiles: 16`, `maxCachedLevel2Tiles: 12`): tiles fora da tela acima do limite recebem `image.dispose()`.
   - Ao dar **zoom out** (`scale < 0.24`), **todos** os tiles de Nível 1 e 2 recebem `.dispose()` imediatamente.
   - No `AtlasController.dispose()`, todas as `ui.Image` (inclusive decodes assíncronos em andamento) são liberadas.
6. **Fotos Reais do Wikimedia Commons (`place_photos.json`):**
   - Usa diretamente o `file_url` original (evitando o erro HTTP 400 do endpoint `/thumb/800px` do Wikimedia Commons).
   - No modal de galeria, `Image.network` usa **`cacheWidth: 1280`**, impedindo que fotos originais 4K/6K consumam 50–96 MB de RAM.

---

## 5. Motor de Renderização, Câmera e Interação

### Projeção e Distância (`AtlasProjection`)
- Projeção **Web Mercator (`EPSG:3857`)** alinhada matematicamente aos scripts Python: `project(GeoPoint) ↔ unproject(Offset)` e `metersPerMapPixel(lat)` para a barra de escala dinâmica (`km · mi`).
- Distâncias geodésicas reais pela fórmula de **Haversine** (`haversineDistanceKm`, `polylineDistanceKm`).

### Câmera 2D (`AtlasController`)
- Suporta `pan`, `zoomAt` (no cursor no Desktop/Web e pinch no Mobile), duplo toque e `rotation` (com botão de reset para o Norte), com projeção afim direta (`mapToScreen` ↔ `screenToMap`) e animações suaves (`flyTo`, `fitPoints`).

### Vetores Compostos e Recorte Costeiro (`AtlasMapPainter`)
- **Performance de vetores (`AtlasVectorCache`):** os 388 segmentos de rios e 14.662 segmentos de estradas romanas são mesclados em **apenas 4 `ui.Path` compostos** (`majorRiversPath`, `minorRiversPath`, `mainRoadsPath`, `secondaryRoadsPath`), reduzindo ~15.050 `drawPath` para **4 chamadas por frame**.
- **Recorte costeiro de impérios:** ao exibir uma Era, os polígonos translúcidos são desenhados em um `saveLayer` e recortados pela `world_land_mask.png` via `BlendMode.dstIn`, acompanhando com precisão o litoral real sem invadir o mar ou lagos.
- **Estradas filtradas por era:** ocultadas automaticamente em eras anteriores a `63 a.C.` (chegada de Roma com Pompeu) com aviso no chip (*"Estradas (63 a.C.+)"*); visíveis a partir de `63 a.C.` ou em *"Mostrar tudo"*.

### Colisão Unificada e *Hit-Testing* Visível
- **Lista única `placedRects`** em ordem de prioridade: paradas da jornada → local selecionado (desenhado primeiro) → rótulos de impérios → cidades/montes/regiões.
- **Posicionamento em 4 direções:** cada rótulo testa `direita → esquerda → acima → abaixo` para evitar sobreposições; marcadores secundários não são desenhados sobre letras de rótulos prioritários.
- **Hit-testing exato (`AtlasRenderedHitTarget`):** cliques testam primeiro as caixas de texto **realmente visíveis** na tela e depois os marcadores visíveis, eliminando cliques em sub-locais ocultos. Sub-locais próximos (`< 1,8 km`, como *Cidade de Davi* e *Most Holy Place* dentro de Jerusalém) ficam acessíveis na seção **"Também neste local"** do card lateral.

---

## 6. Referência da API Pública

### Widget `AletheiaAtlas`
```dart
AletheiaAtlas(
  controller: controller,             // AtlasController? externo opcional
  dataSource: dataSource,             // AtlasDataSource? (ignorado se controller for passado)
  locale: const Locale('pt', 'BR'),   // Locale? (padrão: Localizations.maybeLocaleOf(context))
  initialReference: 'GEN 12',         // Referência USFM ou OSIS inicial opcional
  theme: AtlasThemeData.parchment(),  // Paleta de cores e tipografia
  uiConfig: const AtlasUiConfig.full(), // .full(), .minimal() ou flags individuais
  onPlaceSelected: (place) {},        // Callback ao selecionar um local
  onVerseReferenceTap: (osisRef) {},  // Callback ao tocar em chip de versículo
  onEraSelected: (era) {},            // Callback ao mudar a Era na timeline
  onJourneySelected: (journey) {},    // Callback ao selecionar/ocultar Jornada
  onOpenLink: (uri) {},               // Callback para links externos (ex.: BibleMapper; se null, oculta o botão)
  placeDetailBuilder: (ctx, place, detail, loading, onClose) => ..., // Card customizado
)
```

### Principais métodos do `AtlasController`
- **Ciclo de vida & Idioma:** `initialize()`, `setLocale(Locale)`, `dispose()`
- **Câmera:** `panBy(Offset)`, `zoomAt(double, Offset)`, `zoomIn()`, `zoomOut()`, `setRotation(double)`, `resetNorth()`, `flyTo(GeoPoint)`, `fitPoints(List<GeoPoint>)`
- **Camadas & Timeline:** `setShowPlaces(bool)`, `setShowRivers(bool)`, `setShowRoads(bool)`, `setActiveEra(AtlasEra?)`, `showAllEras()`, `setTimelinePosition(double)` (`0.0..1.0`), `setActiveJourney(AtlasJourney?)` (sincroniza automaticamente a Era da jornada)
- **Pesquisa por Versículo / Capítulo (USFM, OSIS ou número `1..66`):**
  - `placesForVerse('GEN', 12, 10)` / `placesForChapter('GEN', 12)`
  - `placesForReference('GEN 12:10')` / `placesForReference('Gen.12')`
  - `focusOnReference('ACT 16')` / `focusOnRef(AtlasScriptureRef.fromBookNumber(1, chapter: 12)!)`
  - `clearReferenceFilter()`
- **Seleção, Proximidade & Medição:**
  - `selectPlace(AtlasPlace?, {bool fly})`, `selectPlaceBySlug('jerusalem')`
  - `nearbyPlaces(AtlasPlace, {double radiusKm, int limit})`
  - `setMeasureMode(bool)`, `addMeasurePoint(GeoPoint)`, `undoMeasurePoint()`, `clearMeasurePoints()`, `measureDistanceKm`

### Integração com o Banco Local do App Hospedeiro (`DelegatingAtlasDataSource`)
```dart
class AletheiaDbAtlasDataSource extends DelegatingAtlasDataSource {
  AletheiaDbAtlasDataSource() : super(AssetAtlasDataSource());

  @override
  Future<AtlasPlaceDetail?> loadPlaceDetail(AtlasPlace place) async {
    // Exemplo: consultar versículos na tradução ativa do app Aletheia
    // usando os códigos OSIS/USFM de `place.verses`
    return AtlasPlaceDetail(
      place: place,
      description: 'Descrição enriquecida do banco local...',
      verseExcerpts: const [],
    );
  }
}
```

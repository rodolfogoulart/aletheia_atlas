# aletheia_atlas

Um package Flutter **100% offline-first** e multiplataforma (**Mobile, Desktop e Web**) que entrega um widget de **Atlas Bíblico Interativo** em alta definição, construído em Flutter puro (`Canvas` / `CustomPainter`) sem depender de motores externos de mapas (`google_maps_flutter`, `mapbox` ou `flutter_map`).

Para detalhes aprofundados de arquitetura, datasets, pirâmide de imagens, gestão de memória e API completa, consulte a [Documentação Técnica (DOC.md)](DOC.md).

---

## Principais Recursos

- **Mapa Único Contínuo em Relevo 3D Real (NASA SRTM + ETOPO1):**
  - Abrange de **`-11°W` a `74°E` e `10°N` a `54°N`** (da Espanha/Társis e Europa Romana até a Índia, e dos Alpes até o Mar Vermelho completo, Sabá, Ofir, Etiópia/Cuxe e todo o Golfo Pérsico).
  - Pirâmide em 3 níveis (`.webp`) com até **`15.360 × 9.728` px** no mundo inteiro + ultra-detalhe **SRTM `z=10`** na Terra Santa, com **cache LRU, `targetWidth` adaptativo e `ui.Image.dispose()` automático** para baixo consumo de RAM.
- **1.309 Locais Bíblicos (100% do OpenBible.info):**
  - Marcadores cartográficos distintos por subtipo (*grande cidade*, *povoado*, *acampamento*, *monte/cordilheira*, *fortaleza/portão/altar*, *fonte/poço/tanque*, *árvore/jardim*) e grau de certeza (*Seguro / Provável / Proposto*).
  - Colisão inteligente em 4 direções, *hit-testing* exato sobre rótulos visíveis e seção *"Também neste local"* para explorar sub-locais densos (como os portões e tanques de Jerusalém).
- **Pesquisa e Foco por Versículo ou Capítulo Bíblico:**
  - Índice completo sem truncamento (**61 livros, 849 capítulos, 5.552 versículos**) aceitando códigos **USFM** (`GEN 12:10`), **OSIS** (`Gen.12.10`) ou **número do livro (`1..66`)**, tanto via código (`controller.focusOnReference`, `initialReference`) quanto direto na barra de busca.
- **Timeline Interativa de 14 Eras + Impérios Orgânicos + 13 Jornadas Bíblicas:**
  - Impérios recortados com precisão na linha costeira real (`BlendMode.dstIn`), estradas romanas do **Itiner-e** (14.662 trechos filtrados historicamente a partir de `63 a.C.`), 388 trechos de rios e 13 jornadas bíblicas passo a passo sincronizadas com sua era.
- **Galeria de Fotos Reais (Wikimedia Commons) + Link BibleMapper:**
  - 1.506 fotos únicas vinculadas a 1.226 locais (com zoom, créditos/licenças e `cacheWidth: 1280`), além de callback opcional `onOpenLink` para abrir a galeria do BibleMapper mantendo o package livre de dependências extras.
- **Câmera Fluida e Medição de Distância:**
  - Pan, zoom no cursor/pinch, duplo toque, rotação com bússola e régua multi-ponto (Haversine em `km` e `mi`).
- **Localização Nativa (`Locale`):**
  - Suporte embutido para **Português (`pt`)** e **Inglês (`en`)** cobrindo UI, timeline, 14 eras, impérios, 13 jornadas, rios e 389 nomes bíblicos em português (com busca sem acento).
- **UI Completa e Opcional + `AtlasDataSource` Plugável:**
  - Use `AtlasUiConfig.full()` para a interface pronta ou `AtlasUiConfig.minimal()` para construir sua própria UI; estenda `DelegatingAtlasDataSource` para conectar ao banco bíblico do seu app.

---

## Início Rápido

Adicione ao `pubspec.yaml` do seu app:

```yaml
dependencies:
  aletheia_atlas:
    path: ../packages/aletheia_atlas
```

Use o widget `AletheiaAtlas`:

```dart
import 'package:aletheia_atlas/aletheia_atlas.dart';
import 'package:flutter/material.dart';

class AtlasScreen extends StatelessWidget {
  const AtlasScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AletheiaAtlas(
        locale: const Locale('pt', 'BR'),
        initialReference: 'GEN 12', // opcional: aceita USFM ('GEN 12:10') ou OSIS ('Gen.12')
        uiConfig: const AtlasUiConfig.full(), // ou AtlasUiConfig.minimal()
        onVerseReferenceTap: (osisRef) {
          debugPrint('Abrir versículo no leitor: $osisRef');
        },
        onOpenLink: (uri) {
          // Opcional: abrir link externo (ex.: BibleMapper) via url_launcher no app hospedeiro
          debugPrint('Abrir link externo: $uri');
        },
      ),
    );
  }
}
```

---

## Rodando o Exemplo e os Testes

```bash
# Testes unitários do package
flutter test

# App de demonstração (Windows, Chrome, Android ou iOS)
cd example
flutter run
```

---

## Documentação e Créditos

- **[DOC.md](DOC.md):** documentação técnica completa (arquitetura, datasets, pirâmide de tiles, gestão de memória e referência da API).
- **[ATTRIBUTIONS.md](ATTRIBUTIONS.md):** licenças e atribuições obrigatórias (OpenBible.info CC BY 4.0, Itiner-e CC BY 4.0, Natural Earth Domínio Público, NASA SRTM / ETOPO1 e Wikimedia Commons).

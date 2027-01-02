# Aletheia Atlas — Translation Studio

Ferramenta web local em Python (zero dependências externas) para traduzir e revisar todos os datasets do `aletheia_atlas` em múltiplos idiomas.

## Como executar

```bash
python tool/translation/server.py
```

O servidor abre automaticamente em `http://127.0.0.1:8765`.
Opções: `--port 8765`, `--no-browser`.

## Fluxo de dados

1. **Fonte editável (com status de revisão):** `tool/raw_data/l10n/<lang>/translations.json`
   - Salvo automaticamente a cada edição (`Ctrl+S`), nunca sobrescrito ao regenerar os datasets base.
2. **Overlays publicados para o app Flutter:** `assets/data/l10n/<lang>/`
   - Clique em **"Publicar para `assets/data/`"** para gerar os JSONs minificados (`places.json`, `knowledge.json`, `eras.json`, `journeys.json`, `rivers.json`, `basemaps.json`) e registrar automaticamente o idioma em `pubspec.yaml`.

## Recursos da UI

- **Contexto linkado completo:** foto real da Wikimedia Commons, nome moderno, subtipo, coordenadas, versículos vinculados clicáveis (via `tool/translation/bible_verses.json`, exibindo ±3 versículos de contexto) e nomes antigos (Pleiades).
- **Personagens enriquecidos:** exibe verbete do Dicionário Bíblico (`Viz.Bible`), locais vinculados, eventos e resumos (EN + tradução).
- **Rios com mini-mapa:** desenha o traçado real do rio sobre `world_overview.webp`, lista os 5 locais bíblicos mais próximos (em km), extensão aproximada e links diretos para OpenStreetMap e Wikipédia.
- **Eventos, personagens e rios deduplicados:** traduza uma única vez e aplique a todos os locais/segmentos automaticamente.
- **Lote (Exportar / Importar JSON):** gera lotes de itens pendentes com prompt pronto para tradução externa e importa de volta marcando como `IA/Auto` ou `Revisado`.
- **Tradução assistida por API (opcional):** suporte a Gemini, OpenAI, OpenAI-Compatível (OpenRouter/Ollama) e DeepL, enviando contexto geográfico/bíblico junto — a chave fica salva apenas no `localStorage` do navegador.

# Data Attributions & Licenses

`aletheia_atlas` bundles processed derivatives of open geographic and historical datasets. Any application distributing these assets must preserve the attributions below.

## 1. Biblical Places & Scripture References
- **Source:** [OpenBible.info Bible Geocoding Data](https://www.openbible.info/geo/) (`openbibleinfo/Bible-Geocoding-Data`)
- **License:** [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- **Changes made:** Extracted ancient place identifiers, coordinates, types, scholarly confidence scores, Wikidata links, and OSIS/USX scripture references into a compact JSON asset (`assets/data/places.json`) clipped to the Biblical World bounding box.

## 2. Roman Roads
- **Source:** [Itiner-e: A High-Resolution Dataset of Roads of the Roman Empire](https://itiner-e.org/) (Brughmans et al., Zenodo DOI: `10.5281/zenodo.17122148`)
- **License:** [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
- **Changes made:** Reprojected from `EPSG:3395` to `EPSG:4326`, clipped to the Biblical World and Holy Land bounding boxes, simplified via Douglas-Peucker, and exported into compact JSON assets (`assets/data/roads_world.json`, `assets/data/roads_holy_land.json`).

## 3. Coastlines, Rivers & Physical Geography
- **Source:** [Natural Earth](https://www.naturalearthdata.com/) (1:10m / 1:50m Cultural & Physical Vector/Raster Data)
- **License:** Public Domain
- **Changes made:** Clipped to the expanded Biblical World bounding box and rendered into regional WebP basemaps and simplified river polylines (`assets/data/rivers.json`).

## 4. Biblical Events, People, Books Written & Summaries
- **Source:** [Viz.Bible / Theographic Bible Metadata](https://github.com/robertrouse/theographic-bible-metadata) (incorporating Public Domain *Easton's Bible Dictionary*)
- **License:** [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
- **Changes made:** Extracted concise summaries, biblical events, linked people, and books written per place into compact localized JSON assets (`assets/data/place_knowledge_en.json`, `assets/data/place_knowledge_pt.json`).

## 5. Ancient Names & Archaeological Gazetteer Links
- **Source:** [Pleiades Gazetteer of the Ancient World](https://pleiades.stoa.org/)
- **License:** [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/)
- **Changes made:** Cross-linked ancient names, short archaeological descriptions, and canonical Pleiades place URIs for biblical sites into `place_knowledge_*.json`.
